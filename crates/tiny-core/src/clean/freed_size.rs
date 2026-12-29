//! The bytes deleting a cleanup item would free, counted per inode.
//!
//! Only regular files count; symlinks and directory entries do not.
//!
//! - Allocated blocks count, never the logical length.
//! - An inode with several hard links counts once, and only when every link
//!   is inside the item. Otherwise the remaining link keeps its data.
//! - An APFS full clone (`EF_SHARES_ALL_BLOCKS`) shares every block with the
//!   other files of its clone ID. Their allocated size counts once when all
//!   `ATTR_CMNEXT_CLONE_REFCNT` of them are inside the item, else not at all.
//! - A partly shared file (`EF_MAY_SHARE_BLOCKS` only) counts its
//!   `ATTR_CMNEXT_PRIVATESIZE`. Blocks it shares with another file in the same
//!   item are then missed, so this part can be low.
//! - A file that shares nothing counts its allocated blocks, not its private
//!   size, which would also leave out blocks a local snapshot holds.
//! - When the volume cannot answer (not APFS, a failed query, not macOS),
//!   allocated blocks count and the size is only an upper bound.
//!
//! No attribute shows whether a clone family wholly inside the item still
//! shares blocks with an edited clone elsewhere; such a size is too high.
//!
//! A link or clone family split between two items counts in neither. Each
//! item keeps it as [`SharedBlocks`], so items removed together count it
//! once when they hold every link or member between them ([`union_bytes`]).

use super::list_folder::SeenFile;
use std::collections::HashMap;
use std::path::Path;

/// How a file's blocks are shared, as its volume reports it. Only macOS can
/// answer anything but `Unknown`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
pub(crate) enum Sharing {
    /// The volume could not tell.
    Unknown,
    /// Nothing is shared: deleting frees every allocated block.
    Unshared,
    /// Some blocks are shared; only `private` bytes are certainly freed.
    Partial { private: u64 },
    /// Every block is shared with the other files of clone ID `id`, which
    /// has `members` files in total.
    Clone { id: u64, members: u64 },
}

/// What the size rule needs to know about one regular file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct FileFacts {
    pub dev: u64,
    pub ino: u64,
    pub nlink: u64,
    pub allocated: u64,
    pub sharing: Sharing,
}

/// What a walk saw of one clone family.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
struct Family {
    allocated: u64,
    members: u64,
    seen: u64,
}

impl Family {
    fn merge(&mut self, other: &Family) {
        self.allocated = self.allocated.max(other.allocated);
        self.members = self.members.max(other.members);
        self.seen += other.seen;
    }
}

/// An inode as `(device, inode)` or a clone family as `(device, clone ID)`.
type Key = (u64, u64);

/// Blocks an item shares with files outside it, which its own size leaves
/// out: hard-linked inodes with a link elsewhere and clone families with a
/// member elsewhere. Items removed together free them once they hold every
/// link and member between them.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SharedBlocks {
    /// Per inode: the links inside the item and the inode's facts.
    links: Vec<(Key, (u64, FileFacts))>,
    /// Per clone family: what the item holds of it.
    families: Vec<(Key, Family)>,
}

impl SharedBlocks {
    pub fn is_empty(&self) -> bool {
        self.links.is_empty() && self.families.is_empty()
    }

    /// The blocks the item holds part of, each named once: by its clone
    /// family (`true`), or by its inode when the file is no clone.
    pub(crate) fn keys(&self) -> impl Iterator<Item = (bool, Key)> + '_ {
        let links = self
            .links
            .iter()
            .map(|(key, (_, file))| match file.sharing {
                Sharing::Clone { id, .. } => (true, (file.dev, id)),
                _ => (false, *key),
            });
        links.chain(self.families.iter().map(|(key, _)| (true, *key)))
    }

    /// Keeps only what some of `items` together could free: an inode or a
    /// family whose every link or member lies in them. The rest can never be
    /// completed by a selection of these items, so it need not be kept.
    pub fn retain_completable(items: &mut [&mut SharedBlocks]) {
        Self::retain_completed(items, |_, _| true);
    }

    /// `retain_completable`, less what frees nothing even then: a hard-linked
    /// file whose blocks a clone outside `items` holds too. What an item is
    /// left with is what removing all of them frees only because of it.
    pub(crate) fn retain_freeing(items: &mut [&mut SharedBlocks]) {
        Self::retain_completed(items, |file, families| match file.sharing {
            Sharing::Clone { id, .. } => families.contains_key(&(file.dev, id)),
            Sharing::Partial { private } => private > 0,
            Sharing::Unknown | Sharing::Unshared => true,
        });
    }

    /// Keeps the complete families, and the complete inodes `wanted` accepts
    /// given those families.
    fn retain_completed(
        items: &mut [&mut SharedBlocks],
        wanted: impl Fn(&FileFacts, &HashMap<Key, Family>) -> bool,
    ) {
        let mut links: HashMap<Key, (u64, FileFacts)> = HashMap::new();
        let mut families: HashMap<Key, Family> = HashMap::new();
        for item in items.iter() {
            for (key, (seen, file)) in &item.links {
                links.entry(*key).or_insert((0, *file)).0 += seen;
            }
            for (key, family) in &item.families {
                families.entry(*key).or_default().merge(family);
            }
        }
        links.retain(|_, (seen, file)| *seen >= file.nlink);
        // A hard-linked clone joins its family once every link is in.
        for (_, file) in links.values() {
            if let Sharing::Clone { id, members } = file.sharing {
                let member = Family {
                    allocated: file.allocated,
                    members,
                    seen: 1,
                };
                families.entry((file.dev, id)).or_default().merge(&member);
            }
        }
        families.retain(|_, family| family.seen >= family.members);
        links.retain(|_, (_, file)| wanted(file, &families));
        for item in items.iter_mut() {
            item.links.retain(|(key, _)| links.contains_key(key));
            item.families.retain(|(key, _)| families.contains_key(key));
        }
    }
}

/// What the shared blocks of several items free beyond the items' own sizes
/// when the items are removed together, and whether that is only an upper
/// bound. The items must not overlap: a file walked twice would count as two
/// of its links.
pub fn union_bytes<'a>(shared: impl IntoIterator<Item = &'a SharedBlocks>) -> (u64, bool) {
    // Only the facts already gathered are counted; nothing is queried.
    let mut freed = FreedBytes::with_query(|_| Sharing::Unknown);
    for blocks in shared {
        freed.absorb(blocks);
    }
    let (bytes, upper_bound, _) = freed.finish_shared();
    (bytes, upper_bound)
}

/// Accumulates the freed bytes of one item.
pub(crate) struct FreedBytes {
    query: fn(&Path) -> Sharing,
    /// Whether what a listing told of a file spares its query.
    trusts_listing: bool,
    total: u64,
    upper_bound: bool,
    /// Inodes with several links, with the links seen inside the item.
    linked: HashMap<(u64, u64), (u64, FileFacts)>,
    families: HashMap<(u64, u64), Family>,
}

impl Default for FreedBytes {
    fn default() -> Self {
        Self {
            trusts_listing: true,
            ..Self::with_query(sharing_of)
        }
    }
}

impl FreedBytes {
    pub(crate) fn with_query(query: fn(&Path) -> Sharing) -> Self {
        Self {
            query,
            trusts_listing: false,
            total: 0,
            upper_bound: false,
            linked: HashMap::new(),
            families: HashMap::new(),
        }
    }

    /// Adds a regular file inside the item.
    pub(crate) fn add_file(&mut self, path: &Path, file: &SeenFile) {
        let SeenFile {
            dev,
            ino,
            nlink,
            allocated,
            ..
        } = *file;
        if allocated == 0 {
            // Nothing to free, so the volume need not be asked.
            return;
        }
        // A hard-linked inode already seen in this item reuses its first query
        // instead of issuing another APFS `getattrlistat` syscall.
        if nlink > 1 {
            if let Some(entry) = self.linked.get_mut(&(dev, ino)) {
                entry.0 += 1;
                return;
            }
        }
        self.add(FileFacts {
            dev,
            ino,
            nlink,
            allocated,
            sharing: file
                .sharing
                .filter(|_| self.trusts_listing)
                .unwrap_or_else(|| (self.query)(path)),
        });
    }

    pub(crate) fn add(&mut self, file: FileFacts) {
        if file.nlink > 1 {
            self.linked
                .entry((file.dev, file.ino))
                .or_insert((0, file))
                .0 += 1;
        } else {
            self.count(file);
        }
    }

    fn count(&mut self, file: FileFacts) {
        let freed = match file.sharing {
            Sharing::Unknown => {
                self.upper_bound = true;
                file.allocated
            }
            Sharing::Unshared => file.allocated,
            Sharing::Partial { private } => private.min(file.allocated),
            Sharing::Clone { id, members } => {
                let member = Family {
                    allocated: file.allocated,
                    members,
                    seen: 1,
                };
                self.families
                    .entry((file.dev, id))
                    .or_default()
                    .merge(&member);
                0
            }
        };
        self.total = self.total.saturating_add(freed);
    }

    /// Adds what another walk of the same item counted, as if its files were
    /// walked here. The two must have seen different directory entries.
    pub(crate) fn merge(&mut self, mut other: FreedBytes) {
        self.total = self.total.saturating_add(other.total);
        self.upper_bound |= other.upper_bound;
        // The smaller map moves, so joining a deep tree stays cheap.
        if other.linked.len() > self.linked.len() {
            std::mem::swap(&mut self.linked, &mut other.linked);
        }
        for (key, (seen, file)) in other.linked {
            self.linked.entry(key).or_insert((0, file)).0 += seen;
        }
        if other.families.len() > self.families.len() {
            std::mem::swap(&mut self.families, &mut other.families);
        }
        for (key, family) in other.families {
            self.families.entry(key).or_default().merge(&family);
        }
    }

    /// Adds another item's shared blocks, as if its files were walked here.
    fn absorb(&mut self, shared: &SharedBlocks) {
        for (key, (seen, file)) in &shared.links {
            self.linked.entry(*key).or_insert((0, *file)).0 += seen;
        }
        for (key, family) in &shared.families {
            self.families.entry(*key).or_default().merge(family);
        }
    }

    /// The item's freed bytes, and whether that is only an upper bound.
    #[cfg(test)]
    pub(crate) fn finish(self) -> (u64, bool) {
        let (bytes, upper_bound, _) = self.finish_shared();
        (bytes, upper_bound)
    }

    /// `finish`, plus the blocks the item shares with files outside it.
    pub(crate) fn finish_shared(mut self) -> (u64, bool, SharedBlocks) {
        let mut shared = SharedBlocks::default();
        for (key, (seen, file)) in std::mem::take(&mut self.linked) {
            if seen >= file.nlink {
                self.count(file);
            } else {
                shared.links.push((key, (seen, file)));
            }
        }
        let mut total = self.total;
        for (key, family) in self.families {
            if family.seen >= family.members {
                total = total.saturating_add(family.allocated);
            } else {
                shared.families.push((key, family));
            }
        }
        // Stable order, so equal walks give equal values.
        shared.links.sort_unstable_by_key(|(key, _)| *key);
        shared.families.sort_unstable_by_key(|(key, _)| *key);
        (total, self.upper_bound, shared)
    }
}

#[cfg(target_os = "macos")]
pub(crate) fn sharing_of(path: &Path) -> Sharing {
    apfs::sharing(path)
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn sharing_of(_: &Path) -> Sharing {
    Sharing::Unknown
}

/// How `name`'s blocks inside the open folder `dir` are shared: the query
/// `sharing_of` makes, descriptor-relative, for a removal that counts what
/// it unlinks.
#[cfg(target_os = "macos")]
pub(crate) fn sharing_at(dir: std::os::fd::RawFd, name: &std::ffi::CStr) -> Sharing {
    apfs::sharing_at(dir, name)
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn sharing_at(_: std::os::fd::RawFd, _: &std::ffi::CStr) -> Sharing {
    Sharing::Unknown
}

/// The APFS clone attributes, by `getattrlist`. They are "extended common"
/// attributes, requested in the `forkattr` group with
/// `FSOPT_ATTR_CMN_EXTENDED`. A file is asked in two steps: its flags, clone
/// ID and clone count first, then its private size only when that decides:
/// the file shares some blocks and is not a member of a clone family its
/// count covers. Answering the private size reads the file's extents:
/// on the maintainer's Mac 69 µs a file on a cold cache against 1.5 µs for
/// the flags, and most files share nothing.
#[cfg(target_os = "macos")]
pub(super) mod apfs {
    use super::Sharing;
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    use std::path::Path;

    // Missing from the libc crate; values from <sys/attr.h> and <sys/stat.h>.
    const ATTR_CMNEXT_CLONE_REFCNT: u32 = 0x0000_1000;
    const EF_MAY_SHARE_BLOCKS: u64 = 0x0000_0001;
    const EF_SHARES_ALL_BLOCKS: u64 = 0x0000_0040;

    /// The first step: what the volume reads from the inode.
    pub(crate) const SHARING: u32 =
        libc::ATTR_CMNEXT_CLONEID | libc::ATTR_CMNEXT_EXT_FLAGS | ATTR_CMNEXT_CLONE_REFCNT;
    /// The second step, only for a file that shares some blocks.
    const PRIVATE: u32 = libc::ATTR_CMNEXT_PRIVATESIZE;
    /// The reply holds a `u32` length and the returned `attribute_set_t`
    /// (five `u32` groups, `forkattr` last), then only the returned values
    /// in bit order, each 4-byte aligned.
    const RETURNED_FORKATTR: usize = 20;
    const VALUES: usize = 24;

    #[repr(C, align(8))]
    struct Reply([u8; 64]);

    /// The attributes a reply held; `None` for one the volume left out.
    #[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
    struct Attributes {
        private: Option<u64>,
        clone_id: Option<u64>,
        flags: Option<u64>,
        members: Option<u64>,
    }

    impl Attributes {
        /// Whether the private size decides the answer: the file shares
        /// some blocks and is not a member of a clone family it counts.
        fn wants_private(&self) -> bool {
            let Some(flags) = self.flags else {
                return false;
            };
            if flags & EF_SHARES_ALL_BLOCKS != 0 {
                return self.family().is_none();
            }
            flags & EF_MAY_SHARE_BLOCKS != 0
        }

        fn family(&self) -> Option<(u64, u64)> {
            match (self.clone_id, self.members) {
                (Some(id), Some(members @ 2..)) => Some((id, members)),
                _ => None,
            }
        }
    }

    pub(super) fn sharing(path: &Path) -> Sharing {
        let Ok(path) = CString::new(path.as_os_str().as_bytes()) else {
            return Sharing::Unknown;
        };
        sharing_at(libc::AT_FDCWD, &path)
    }

    /// `sharing` of `name` inside the open folder `dir` (or the working
    /// directory for `AT_FDCWD`), never following a final symlink.
    pub(crate) fn sharing_at(dir: libc::c_int, name: &std::ffi::CStr) -> Sharing {
        let Some(mut attributes) = query(dir, name, SHARING) else {
            return Sharing::Unknown;
        };
        if attributes.wants_private() {
            attributes.private = query(dir, name, PRIVATE).and_then(|a| a.private);
        }
        classify(attributes)
    }

    /// One `getattrlistat` for the `forkattr` bits in `requested`; `None`
    /// when the call fails.
    fn query(dir: libc::c_int, name: &std::ffi::CStr, requested: u32) -> Option<Attributes> {
        let mut request = libc::attrlist {
            bitmapcount: libc::ATTR_BIT_MAP_COUNT,
            reserved: 0,
            commonattr: libc::ATTR_CMN_RETURNED_ATTRS,
            volattr: 0,
            dirattr: 0,
            fileattr: 0,
            forkattr: requested,
        };
        let mut reply = Reply([0; 64]);
        // SAFETY: `name` is NUL-terminated, `dir` is a live descriptor or
        // AT_FDCWD, and both buffers outlive the call, which writes at most
        // `reply.0.len()` bytes. `FSOPT_NOFOLLOW` reads a final symlink
        // itself, never its target.
        let rc = unsafe {
            libc::getattrlistat(
                dir,
                name.as_ptr(),
                (&mut request as *mut libc::attrlist).cast(),
                reply.0.as_mut_ptr().cast(),
                reply.0.len(),
                (libc::FSOPT_NOFOLLOW | libc::FSOPT_ATTR_CMN_EXTENDED).into(),
            )
        };
        (rc == 0).then(|| parse(&reply.0))
    }

    fn parse(reply: &[u8]) -> Attributes {
        let Some(returned) = read::<4>(reply, RETURNED_FORKATTR).map(u32::from_ne_bytes) else {
            return Attributes::default();
        };
        parse_values(returned, reply, VALUES)
    }

    /// How a file is shared, from the `SHARING` values a listing's record
    /// holds from `at` on. `None` when it takes a query of its own: the volume
    /// told no flags, or the private size decides.
    pub(crate) fn sharing_listed(returned: u32, record: &[u8], at: usize) -> Option<Sharing> {
        let attributes = parse_values(returned, record, at);
        (attributes.flags.is_some() && !attributes.wants_private()).then(|| classify(attributes))
    }

    /// The values `returned` names, packed from `at` on.
    fn parse_values(returned: u32, reply: &[u8], mut at: usize) -> Attributes {
        let mut next = |bit: u32| -> Option<u64> {
            if returned & bit == 0 {
                return None;
            }
            if bit == ATTR_CMNEXT_CLONE_REFCNT {
                let value = read::<4>(reply, at).map(u32::from_ne_bytes)?;
                at += 4;
                return Some(u64::from(value));
            }
            let value = read::<8>(reply, at).map(u64::from_ne_bytes)?;
            at += 8;
            Some(value)
        };
        // Read in bit order, as packed.
        Attributes {
            private: next(libc::ATTR_CMNEXT_PRIVATESIZE),
            clone_id: next(libc::ATTR_CMNEXT_CLONEID),
            flags: next(libc::ATTR_CMNEXT_EXT_FLAGS),
            members: next(ATTR_CMNEXT_CLONE_REFCNT),
        }
    }

    pub(crate) fn read<const N: usize>(reply: &[u8], at: usize) -> Option<[u8; N]> {
        reply.get(at..at + N)?.try_into().ok()
    }

    /// Without the flags the volume cannot tell. A file the flags show
    /// sharing some blocks also needs its private size, so without one it
    /// is unknown; a file they show sharing nothing does not.
    fn classify(attributes: Attributes) -> Sharing {
        let Some(flags) = attributes.flags else {
            return Sharing::Unknown;
        };
        if flags & EF_SHARES_ALL_BLOCKS != 0 {
            if let Some((id, members)) = attributes.family() {
                return Sharing::Clone { id, members };
            }
            // Clone of something the family count does not cover.
            return partial(attributes.private);
        }
        if flags & EF_MAY_SHARE_BLOCKS != 0 {
            return partial(attributes.private);
        }
        Sharing::Unshared
    }

    fn partial(private: Option<u64>) -> Sharing {
        match private {
            // `off_t`: a negative value would be nonsense, so it frees nothing.
            Some(private) => Sharing::Partial {
                private: if (private as i64) < 0 { 0 } else { private },
            },
            None => Sharing::Unknown,
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        fn reply(returned: u32, values: &[&[u8]]) -> Vec<u8> {
            let mut out = vec![0u8; VALUES];
            out[RETURNED_FORKATTR..VALUES].copy_from_slice(&returned.to_ne_bytes());
            for value in values {
                out.extend_from_slice(value);
            }
            out
        }

        /// Every attribute either step asks for.
        const BOTH: u32 = SHARING | PRIVATE;

        fn sharing_of_reply(reply: &[u8]) -> Sharing {
            classify(parse(reply))
        }

        #[test]
        fn parses_only_the_returned_attributes_in_bit_order() {
            let all = reply(
                BOTH,
                &[
                    &0u64.to_ne_bytes(),
                    &9u64.to_ne_bytes(),
                    &(EF_MAY_SHARE_BLOCKS | EF_SHARES_ALL_BLOCKS).to_ne_bytes(),
                    &3u32.to_ne_bytes(),
                ],
            );
            assert_eq!(sharing_of_reply(&all), Sharing::Clone { id: 9, members: 3 });

            let no_refcnt = reply(
                BOTH & !ATTR_CMNEXT_CLONE_REFCNT,
                &[
                    &0u64.to_ne_bytes(),
                    &9u64.to_ne_bytes(),
                    &EF_SHARES_ALL_BLOCKS.to_ne_bytes(),
                ],
            );
            assert_eq!(
                sharing_of_reply(&no_refcnt),
                Sharing::Partial { private: 0 }
            );

            let edited = reply(
                BOTH,
                &[
                    &16_384u64.to_ne_bytes(),
                    &4u64.to_ne_bytes(),
                    &EF_MAY_SHARE_BLOCKS.to_ne_bytes(),
                    &1u32.to_ne_bytes(),
                ],
            );
            assert_eq!(
                sharing_of_reply(&edited),
                Sharing::Partial { private: 16_384 }
            );

            let unshared = reply(
                BOTH,
                &[
                    &4096u64.to_ne_bytes(),
                    &5u64.to_ne_bytes(),
                    &0u64.to_ne_bytes(),
                    &1u32.to_ne_bytes(),
                ],
            );
            assert_eq!(sharing_of_reply(&unshared), Sharing::Unshared);
        }

        #[test]
        fn the_first_step_answers_unshared_files_and_full_clones() {
            assert_eq!(SHARING & PRIVATE, 0, "the first step never asks");
            let first = |flags: u64, members: u32| {
                parse(&reply(
                    SHARING,
                    &[
                        &9u64.to_ne_bytes(),
                        &flags.to_ne_bytes(),
                        &members.to_ne_bytes(),
                    ],
                ))
            };
            let unshared = first(0, 1);
            assert!(!unshared.wants_private());
            assert_eq!(classify(unshared), Sharing::Unshared);
            let clone = first(EF_MAY_SHARE_BLOCKS | EF_SHARES_ALL_BLOCKS, 2);
            assert!(!clone.wants_private());
            assert_eq!(classify(clone), Sharing::Clone { id: 9, members: 2 });
        }

        #[test]
        fn a_file_sharing_some_blocks_needs_its_private_size() {
            let first = |flags: u64, members: u32| {
                parse(&reply(
                    SHARING,
                    &[
                        &9u64.to_ne_bytes(),
                        &flags.to_ne_bytes(),
                        &members.to_ne_bytes(),
                    ],
                ))
            };
            for attributes in [
                first(EF_MAY_SHARE_BLOCKS, 1),
                // A clone whose family count does not cover it.
                first(EF_SHARES_ALL_BLOCKS, 1),
            ] {
                assert!(attributes.wants_private(), "{attributes:?}");
                assert_eq!(classify(attributes), Sharing::Unknown, "not asked yet");
                let answered = Attributes {
                    private: Some(8192),
                    ..attributes
                };
                assert_eq!(classify(answered), Sharing::Partial { private: 8192 });
            }
        }

        #[test]
        fn a_volume_without_the_flags_is_unknown() {
            let nothing = parse(&reply(0, &[]));
            assert!(!nothing.wants_private());
            assert_eq!(classify(nothing), Sharing::Unknown);
            assert_eq!(sharing_of_reply(&[0u8; 8]), Sharing::Unknown, "short reply");
            // The flags alone settle a file that shares nothing.
            let flags_only = reply(libc::ATTR_CMNEXT_EXT_FLAGS, &[&0u64.to_ne_bytes()]);
            assert_eq!(sharing_of_reply(&flags_only), Sharing::Unshared);
            let shares = reply(
                libc::ATTR_CMNEXT_EXT_FLAGS,
                &[&EF_MAY_SHARE_BLOCKS.to_ne_bytes()],
            );
            assert_eq!(sharing_of_reply(&shares), Sharing::Unknown);
        }

        /// The answer one query asking every attribute at once gives.
        fn in_one_call(path: &Path) -> Sharing {
            let name = CString::new(path.as_os_str().as_bytes()).unwrap();
            query(libc::AT_FDCWD, &name, BOTH).map_or(Sharing::Unknown, classify)
        }

        #[test]
        fn real_files_get_the_one_call_answer_in_two_steps() {
            let dir = tempfile::tempdir().unwrap();
            let (original, copy) = (dir.path().join("a"), dir.path().join("b"));
            std::fs::write(&original, vec![7u8; 64 * 1024]).unwrap();
            assert_eq!(sharing(&original), Sharing::Unshared);
            assert_eq!(sharing(&original), in_one_call(&original));
            let (from, to) = (
                CString::new(original.as_os_str().as_bytes()).unwrap(),
                CString::new(copy.as_os_str().as_bytes()).unwrap(),
            );
            // SAFETY: both paths are NUL-terminated.
            if unsafe { libc::clonefile(from.as_ptr(), to.as_ptr(), 0) } != 0 {
                return; // Not APFS: nothing more to compare.
            }
            assert!(matches!(
                sharing(&original),
                Sharing::Clone { members: 2, .. }
            ));
            assert_eq!(sharing(&original), in_one_call(&original));
            // An edited clone keeps some blocks shared.
            use std::io::{Seek, SeekFrom, Write};
            let mut file = std::fs::OpenOptions::new().write(true).open(&copy).unwrap();
            file.seek(SeekFrom::Start(0)).unwrap();
            file.write_all(&[1u8; 4096]).unwrap();
            file.sync_all().unwrap();
            match sharing(&copy) {
                Sharing::Partial { private } => assert!(private < 64 * 1024, "{private}"),
                other => panic!("an edited clone shares some blocks: {other:?}"),
            }
            assert_eq!(sharing(&copy), in_one_call(&copy));
            assert_eq!(sharing(&original), in_one_call(&original));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const BLOCK: u64 = 4096;

    fn file(ino: u64, nlink: u64, sharing: Sharing) -> FileFacts {
        FileFacts {
            dev: 1,
            ino,
            nlink,
            allocated: 3 * BLOCK,
            sharing,
        }
    }

    fn measure(files: &[FileFacts]) -> (u64, bool) {
        let mut freed = FreedBytes::default();
        for file in files {
            freed.add(*file);
        }
        freed.finish()
    }

    #[test]
    fn unshared_files_count_their_allocated_blocks() {
        let files = [file(1, 1, Sharing::Unshared), file(2, 1, Sharing::Unshared)];
        assert_eq!(measure(&files), (6 * BLOCK, false));
    }

    #[test]
    fn a_hard_link_counts_once_and_only_when_every_link_is_inside() {
        let linked = file(1, 2, Sharing::Unshared);
        assert_eq!(measure(&[linked, linked]), (3 * BLOCK, false));
        assert_eq!(measure(&[linked]), (0, false), "a link outside the item");
    }

    #[test]
    fn a_clone_family_counts_once_and_only_when_every_member_is_inside() {
        let member = |ino| file(ino, 1, Sharing::Clone { id: 7, members: 2 });
        assert_eq!(measure(&[member(1), member(2)]), (3 * BLOCK, false));
        assert_eq!(measure(&[member(1)]), (0, false), "a member outside");
        let other_volume = FileFacts {
            dev: 2,
            ..member(2)
        };
        assert_eq!(measure(&[member(1), other_volume]), (0, false));
    }

    #[test]
    fn a_clone_member_counts_only_with_every_link_inside() {
        let linked = file(1, 2, Sharing::Clone { id: 7, members: 2 });
        let other = file(2, 1, Sharing::Clone { id: 7, members: 2 });
        assert_eq!(measure(&[linked, other]), (0, false));
        assert_eq!(measure(&[linked, other, linked]), (3 * BLOCK, false));
    }

    #[test]
    fn a_partly_shared_file_counts_its_private_bytes() {
        let edited = file(1, 1, Sharing::Partial { private: BLOCK });
        assert_eq!(measure(&[edited]), (BLOCK, false));
        let odd = file(
            2,
            1,
            Sharing::Partial {
                private: 99 * BLOCK,
            },
        );
        assert_eq!(measure(&[odd]), (3 * BLOCK, false), "never above allocated");
    }

    /// What an item made of `files` shares with files outside it.
    fn shared(files: &[FileFacts]) -> SharedBlocks {
        let mut freed = FreedBytes::default();
        for file in files {
            freed.add(*file);
        }
        freed.finish_shared().2
    }

    #[test]
    fn a_link_or_family_split_between_items_counts_once_in_their_union() {
        let linked = file(1, 2, Sharing::Unshared);
        let (a, b) = (shared(&[linked]), shared(&[linked]));
        assert_eq!(union_bytes([&a]), (0, false), "one item alone");
        assert_eq!(union_bytes([&a, &b]), (3 * BLOCK, false), "once");

        let member = |ino| file(ino, 1, Sharing::Clone { id: 7, members: 3 });
        let (a, b) = (shared(&[member(1), member(2)]), shared(&[member(3)]));
        assert_eq!(union_bytes([&a]), (0, false));
        assert_eq!(union_bytes([&a, &b]), (3 * BLOCK, false));

        // A clone with one link in each item joins its family only in the union.
        let linked_clone = file(4, 2, Sharing::Clone { id: 8, members: 2 });
        let other = file(5, 1, Sharing::Clone { id: 8, members: 2 });
        let (a, b) = (shared(&[linked_clone, other]), shared(&[linked_clone]));
        assert_eq!(union_bytes([&a, &b]), (3 * BLOCK, false));

        let unknown = file(6, 2, Sharing::Unknown);
        let (a, b) = (shared(&[unknown]), shared(&[unknown]));
        assert_eq!(union_bytes([&a, &b]), (3 * BLOCK, true), "upper bound");
    }

    #[test]
    fn only_what_the_items_could_complete_together_is_kept() {
        let linked = file(1, 2, Sharing::Unshared);
        let with_outside = file(2, 3, Sharing::Unshared);
        let member = |ino| file(ino, 1, Sharing::Clone { id: 7, members: 3 });
        let mut a = shared(&[linked, with_outside, member(3)]);
        let mut b = shared(&[linked, with_outside, member(4)]);
        SharedBlocks::retain_completable(&mut [&mut a, &mut b]);
        assert_eq!(a, shared(&[linked]), "a third link or member is elsewhere");
        assert_eq!(b, shared(&[linked]));
        assert_eq!(union_bytes([&a, &b]), (3 * BLOCK, false));
    }

    #[test]
    fn an_unknown_answer_counts_allocated_blocks_as_an_upper_bound() {
        let files = [file(1, 1, Sharing::Unknown), file(2, 1, Sharing::Unshared)];
        assert_eq!(measure(&files), (6 * BLOCK, true));
    }
}
