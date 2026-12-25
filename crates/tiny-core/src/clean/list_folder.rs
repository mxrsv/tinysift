//! A folder's entries with what the size walks need to know of each one.
//!
//! On macOS one `getattrlistbulk` answers for many entries, clone facts
//! included, where `read_dir` takes an `lstat` and a `getattrlist` more per
//! file. It is only a faster way to the same answer: a folder it cannot read
//! whole is read again the slow way, which also records why.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

use super::freed_size::Sharing;
use super::fs_safe::read_entries;
use super::scan_context::ScanContext;

/// What a walk learned of a regular file, as `lstat` reports it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct SeenFile {
    pub dev: u64,
    pub ino: u64,
    pub nlink: u64,
    /// The space it takes on disk, in bytes.
    pub allocated: u64,
    /// Its modification time, in Unix seconds.
    pub mtime: i64,
    /// How its blocks are shared, when the listing already told.
    pub sharing: Option<Sharing>,
}

impl From<&fs::Metadata> for SeenFile {
    fn from(meta: &fs::Metadata) -> Self {
        Self {
            dev: meta.dev(),
            ino: meta.ino(),
            nlink: meta.nlink(),
            allocated: crate::space_lens::allocated(meta),
            mtime: meta.mtime(),
            sharing: None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Entry {
    File(SeenFile),
    /// A folder, with the device of what it shows: the mounted volume's at a
    /// mount point.
    Folder {
        dev: u64,
    },
    /// A symlink, a socket and the like.
    Other,
}

impl From<&fs::Metadata> for Entry {
    fn from(meta: &fs::Metadata) -> Self {
        let kind = meta.file_type();
        if kind.is_file() {
            Self::File(meta.into())
        } else if kind.is_dir() {
            Self::Folder { dev: meta.dev() }
        } else {
            Self::Other
        }
    }
}

/// Space one thread's listings reuse.
#[derive(Default)]
pub(crate) struct Buffer {
    #[cfg(target_os = "macos")]
    words: Vec<u64>,
    /// The last device asked about, and whether it holds APFS.
    #[cfg(target_os = "macos")]
    apfs: Option<(u64, bool)>,
}

/// Lists `dir`, a folder on `device`. An entry that is a symlink is never
/// followed. Read failures are recorded in `ctx` under `walk_root`, as
/// `read_entries` records them.
pub(crate) fn list_folder(
    walk_root: &Path,
    dir: &Path,
    device: u64,
    ctx: &ScanContext<'_>,
    buffer: &mut Buffer,
) -> Vec<(PathBuf, Entry)> {
    #[cfg(target_os = "macos")]
    if let Ok(entries) = bulk::list(dir, device, buffer) {
        return entries;
    }
    #[cfg(not(target_os = "macos"))]
    let _ = (device, buffer);
    read_entries(walk_root, dir, ctx)
        .into_iter()
        .map(|(path, meta)| (path, Entry::from(&meta)))
        .collect()
}

#[cfg(target_os = "macos")]
mod bulk {
    use super::{Buffer, Entry, SeenFile};
    use crate::clean::freed_size::apfs;
    use std::ffi::OsStr;
    use std::fs::{self, File};
    use std::io::{self, ErrorKind};
    use std::os::fd::AsRawFd;
    use std::os::macos::fs::MetadataExt as _;
    use std::os::unix::ffi::OsStrExt;
    use std::os::unix::fs::{MetadataExt, OpenOptionsExt};
    use std::path::{Path, PathBuf};

    /// Holds several hundred entries; one thread keeps one buffer.
    const BUFFER_BYTES: usize = 128 * 1024;

    // Missing from the libc crate; values from <sys/attr.h> and <sys/vnode.h>.
    const ATTR_CMN_ERROR: u32 = 0x2000_0000;
    const SF_DATALESS: u32 = 0x4000_0000;
    const VREG: u32 = 1;
    const VDIR: u32 = 2;

    const COMMON: u32 = libc::ATTR_CMN_NAME
        | libc::ATTR_CMN_DEVID
        | libc::ATTR_CMN_OBJTYPE
        | libc::ATTR_CMN_MODTIME
        | libc::ATTR_CMN_FILEID;
    const FILE: u32 = libc::ATTR_FILE_LINKCOUNT | libc::ATTR_FILE_ALLOCSIZE;

    /// Every entry of `dir`, or an error when any of it could not be read, so
    /// the caller reads all of `dir` another way.
    pub(super) fn list(
        dir: &Path,
        device: u64,
        buffer: &mut Buffer,
    ) -> io::Result<Vec<(PathBuf, Entry)>> {
        if buffer.apfs == Some((device, false)) {
            return Err(unusable());
        }
        let folder = fs::OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_DIRECTORY | libc::O_NOFOLLOW)
            .open(dir)?;
        let meta = folder.metadata()?;
        // A dataless folder's entries are still in the cloud.
        if meta.dev() != device || meta.st_flags() & SF_DATALESS != 0 {
            return Err(unusable());
        }
        let on_apfs = match buffer.apfs {
            Some((known, answer)) if known == device => answer,
            _ => is_apfs(&folder)?,
        };
        buffer.apfs = Some((device, on_apfs));
        if !on_apfs {
            return Err(unusable());
        }
        buffer.words.resize(BUFFER_BYTES / 8, 0);
        let mut entries = Vec::new();
        loop {
            let count = fill(&folder, &mut buffer.words)?;
            if count == 0 {
                return Ok(entries);
            }
            // SAFETY: the vector's initialized words, read as bytes.
            let mut rest = unsafe {
                std::slice::from_raw_parts(buffer.words.as_ptr().cast::<u8>(), BUFFER_BYTES)
            };
            for _ in 0..count {
                let (record, after) = split_record(rest).ok_or_else(unusable)?;
                entries.push(entry(dir, device, record)?);
                rest = after;
            }
        }
    }

    /// Only APFS is asked: for a volume without a bulk listing of its own the
    /// kernel makes one up, which leaves out entries it cannot read and says
    /// nothing.
    fn is_apfs(folder: &File) -> io::Result<bool> {
        // SAFETY: an all-zero `statfs` is valid, and the call only fills it.
        let mut volume: libc::statfs = unsafe { std::mem::zeroed() };
        // SAFETY: `folder` is open and `volume` outlives the call.
        if unsafe { libc::fstatfs(folder.as_raw_fd(), &mut volume) } != 0 {
            return Err(io::Error::last_os_error());
        }
        let name = volume.f_fstypename.map(|byte| byte as u8);
        Ok(name.starts_with(b"apfs\0"))
    }

    fn unusable() -> io::Error {
        ErrorKind::InvalidData.into()
    }

    /// Puts the next records in `words` and returns how many: 0 at the end.
    fn fill(folder: &File, words: &mut [u64]) -> io::Result<usize> {
        let mut request = libc::attrlist {
            bitmapcount: libc::ATTR_BIT_MAP_COUNT,
            reserved: 0,
            commonattr: libc::ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_ERROR | COMMON,
            volattr: 0,
            dirattr: libc::ATTR_DIR_MOUNTSTATUS,
            fileattr: FILE,
            forkattr: apfs::SHARING,
        };
        loop {
            // SAFETY: `folder` is open, and both buffers outlive the call,
            // which writes at most the length given.
            let count = unsafe {
                libc::getattrlistbulk(
                    folder.as_raw_fd(),
                    (&mut request as *mut libc::attrlist).cast(),
                    words.as_mut_ptr().cast(),
                    std::mem::size_of_val(words),
                    (libc::FSOPT_NOFOLLOW | libc::FSOPT_ATTR_CMN_EXTENDED).into(),
                )
            };
            match usize::try_from(count) {
                Ok(count) => return Ok(count),
                Err(_) => {
                    let error = io::Error::last_os_error();
                    if error.kind() != ErrorKind::Interrupted {
                        return Err(error);
                    }
                }
            }
        }
    }

    /// The first record, which starts with its own length, and what follows.
    fn split_record(bytes: &[u8]) -> Option<(&[u8], &[u8])> {
        let length = u32::from_ne_bytes(apfs::read(bytes, 0)?) as usize;
        (length >= 4).then_some(())?;
        bytes.split_at_checked(length)
    }

    /// One record: its length, the returned `attribute_set_t`, then only the
    /// returned values in bit order, each 4-byte aligned.
    struct Values<'a> {
        record: &'a [u8],
        at: usize,
    }

    impl Values<'_> {
        fn next<const N: usize>(&mut self) -> Option<[u8; N]> {
            let value = apfs::read(self.record, self.at)?;
            self.at += N;
            Some(value)
        }

        fn u32(&mut self) -> Option<u32> {
            self.next().map(u32::from_ne_bytes)
        }

        /// A name is kept elsewhere in the record, as an offset from here.
        fn name(&mut self) -> Option<&OsStr> {
            let from = self.at;
            let offset = self.next().map(i32::from_ne_bytes)?;
            let length = self.u32()? as usize;
            let start = from.checked_add_signed(offset as isize)?;
            let bytes = self.record.get(start..start.checked_add(length)?)?;
            // The length counts the closing NUL.
            let (_, name) = bytes.split_last()?;
            (!name.is_empty()).then(|| OsStr::from_bytes(name))
        }
    }

    fn entry(dir: &Path, device: u64, record: &[u8]) -> io::Result<(PathBuf, Entry)> {
        let parsed = parse(record).ok_or_else(unusable)?;
        let path = dir.join(parsed.name);
        let entry = match parsed.entry {
            // A folder of another device is passed over, so `lstat` confirms it.
            Some(Entry::Folder { dev }) if dev != device => None,
            told => told,
        };
        let entry = match entry {
            Some(entry) => entry,
            None => Entry::from(&fs::symlink_metadata(&path)?),
        };
        Ok((path, entry))
    }

    pub(super) struct Parsed {
        pub(super) name: std::ffi::OsString,
        /// `None` when only `lstat` can tell: at a mount point the listing
        /// shows the folder under the mounted volume.
        pub(super) entry: Option<Entry>,
    }

    /// `None` when the record misses something the walk needs.
    pub(super) fn parse(record: &[u8]) -> Option<Parsed> {
        let mut values = Values { record, at: 4 };
        let common = values.u32()?;
        let _volume = values.u32()?;
        let dir = values.u32()?;
        let file = values.u32()?;
        let fork = values.u32()?;
        if common & ATTR_CMN_ERROR != 0 && values.u32()? != 0 {
            return None;
        }
        if common & COMMON != COMMON {
            return None;
        }
        let name = values.name()?.to_os_string();
        // As `st_dev`, a signed 32-bit number widened.
        let dev = i32::from_ne_bytes(values.next()?) as u64;
        let kind = values.u32()?;
        let mtime = i64::from_ne_bytes(values.next()?);
        let _nanoseconds: [u8; 8] = values.next()?;
        let ino = u64::from_ne_bytes(values.next()?);
        let entry = match kind {
            VDIR => {
                let plain = dir & libc::ATTR_DIR_MOUNTSTATUS != 0 && values.u32()? == 0;
                plain.then_some(Entry::Folder { dev })
            }
            VREG => {
                if file & FILE != FILE {
                    return None;
                }
                let nlink = values.u32()?.into();
                // `off_t`: a negative value would be nonsense.
                let allocated = i64::from_ne_bytes(values.next()?).try_into().ok()?;
                Some(Entry::File(SeenFile {
                    dev,
                    ino,
                    nlink,
                    allocated,
                    mtime,
                    sharing: apfs::sharing_listed(fork, record, values.at),
                }))
            }
            _ => Some(Entry::Other),
        };
        Some(Parsed { name, entry })
    }
}

#[cfg(test)]
mod tests;
