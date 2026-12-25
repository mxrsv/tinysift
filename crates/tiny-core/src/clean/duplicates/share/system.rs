//! The real volume: APFS clones, macOS metadata and the atomic swap. Off
//! macOS every call answers "not supported".

#[cfg(not(target_os = "macos"))]
pub(super) const CHMOD_NOFOLLOW: libc::c_int = 0;
#[cfg(target_os = "macos")]
pub(super) const CHMOD_NOFOLLOW: libc::c_int = libc::AT_SYMLINK_NOFOLLOW;

/// The startup volume as macOS runs it.
pub struct SystemVolume;

/// Free bytes of the startup volume right now, without what macOS could
/// purge: the figure a held snapshot keeps from rising.
pub fn startup_free_bytes() -> Option<u64> {
    #[cfg(target_os = "macos")]
    return crate::sys::startup_capacity_live().map(|c| c.available_bytes);
    #[cfg(not(target_os = "macos"))]
    None
}

#[cfg(not(target_os = "macos"))]
mod other {
    use std::ffi::CStr;
    use std::fs::{File, Metadata};
    use std::io;
    use std::os::fd::BorrowedFd;
    use std::path::Path;

    use super::super::{Description, Role, ShareSkip, ShareVolume};

    impl ShareVolume for super::SystemVolume {
        fn refuses(&self, _: Role, _: &Path, _: &File, _: &Metadata) -> Option<ShareSkip> {
            Some(ShareSkip::NotSupported)
        }

        fn clone_file(&self, _: &File, _: BorrowedFd<'_>, _: &CStr) -> io::Result<()> {
            Err(io::Error::from_raw_os_error(libc::ENOTSUP))
        }

        fn copy_metadata(&self, _: &File, _: &File) -> io::Result<()> {
            Err(io::Error::from_raw_os_error(libc::ENOTSUP))
        }

        fn describe(&self, _: &File) -> io::Result<Description> {
            Err(io::Error::from_raw_os_error(libc::ENOTSUP))
        }

        fn swap(&self, _: BorrowedFd<'_>, _: &CStr, _: &CStr) -> io::Result<()> {
            Err(io::Error::from_raw_os_error(libc::ENOTSUP))
        }
    }
}

#[cfg(target_os = "macos")]
mod apple {
    use std::collections::BTreeMap;
    use std::ffi::{CStr, CString};
    use std::fs::{File, Metadata, Permissions};
    use std::io;
    use std::os::fd::{AsRawFd, BorrowedFd};
    use std::os::macos::fs::MetadataExt;
    use std::os::unix::fs::PermissionsExt;
    use std::path::Path;

    use super::super::{Description, Role, ShareSkip, ShareVolume};
    use crate::clean::large_files::discovery::is_dataless;

    /// Attributes macOS writes and guards itself: which app made a file, and
    /// which apps the user opened it with. No program can set or remove
    /// them, so the clone may differ in them.
    const SYSTEM_ATTRIBUTES: &[&[u8]] = &[b"com.apple.provenance", b"com.apple.macl"];
    const RESOURCE_FORK: &[u8] = b"com.apple.ResourceFork";
    const COMPRESSED: &[u8] = b"com.apple.decmpfs";
    /// How a synced file's attributes start (iCloud Drive and other cloud
    /// services, on the file or on a folder above it).
    const CLOUD_ATTRIBUTES: &[&[u8]] = &[b"com.apple.fileprovider", b"com.apple.file-provider"];
    /// Flags a clone can carry and the swap does not mind. `UF_TRACKED`, set
    /// by macOS on a file with a document ID, is refused apart.
    const PLAIN_FLAGS: u32 = libc::UF_NODUMP | libc::UF_HIDDEN | libc::UF_TRACKED;

    // <sys/acl.h>, missing from the libc crate.
    const ACL_TYPE_EXTENDED: libc::c_int = 0x0000_0100;
    extern "C" {
        fn acl_get_fd_np(fd: libc::c_int, kind: libc::c_int) -> *mut libc::c_void;
        fn acl_to_text(acl: *mut libc::c_void, length: *mut libc::ssize_t) -> *mut libc::c_char;
        fn acl_free(object: *mut libc::c_void) -> libc::c_int;
    }

    impl ShareVolume for super::SystemVolume {
        fn refuses(
            &self,
            role: Role,
            path: &Path,
            file: &File,
            meta: &Metadata,
        ) -> Option<ShareSkip> {
            let flags = meta.st_flags();
            if is_dataless(meta) || is_synced(path) {
                return Some(ShareSkip::Cloud);
            }
            if flags & libc::UF_COMPRESSED != 0 {
                return Some(ShareSkip::SpecialStorage);
            }
            if flags & !PLAIN_FLAGS != 0 {
                return Some(ShareSkip::Locked);
            }
            // The ID ties a document to the versions macOS saved of it. No
            // program can give it to another file, so they would be lost.
            if role == Role::Copy && flags & libc::UF_TRACKED != 0 {
                return Some(ShareSkip::MetadataNotKept("saved versions".into()));
            }
            let unread = |e: io::Error| Some(ShareSkip::MetadataNotKept(e.to_string()));
            match attribute_names(file) {
                Ok(names) => {
                    if names
                        .iter()
                        .any(|n| [RESOURCE_FORK, COMPRESSED].contains(&n.to_bytes()))
                    {
                        return Some(ShareSkip::SpecialStorage);
                    }
                }
                Err(e) => return unread(e),
            }
            match access_list(file) {
                // A rule that denies something, deletion most often, would
                // also hold the clone where it is.
                Ok(Some(text)) if text.contains(":deny") => Some(ShareSkip::Locked),
                Ok(_) => None,
                Err(e) => unread(e),
            }
        }

        fn clone_file(&self, keeper: &File, dir: BorrowedFd<'_>, name: &CStr) -> io::Result<()> {
            // SAFETY: both descriptors are live and `name` is NUL-terminated.
            check(unsafe {
                libc::fclonefileat(keeper.as_raw_fd(), dir.as_raw_fd(), name.as_ptr(), 0)
            })
        }

        fn copy_metadata(&self, from: &File, to: &File) -> io::Result<()> {
            // copyfile(3) removes the attributes that came from the keeper,
            // then copies the access list, the attributes, the owner, the
            // mode, the flags and the times.
            // SAFETY: both descriptors are live; no state is passed.
            check(unsafe {
                libc::fcopyfile(
                    from.as_raw_fd(),
                    to.as_raw_fd(),
                    std::ptr::null_mut(),
                    libc::COPYFILE_METADATA,
                )
            })?;
            let meta = from.metadata()?;
            set_times(to, &meta)?;
            // Finder's Date Added, which Downloads is often sorted by. Not
            // every volume keeps one, so a refusal is not a loss to report.
            if let Ok(added) = date_added(from) {
                let _ = set_date_added(to, added);
            }
            // Last: every copyfile(3) call may change a quarantine again.
            restore_attributes(from, to)?;
            match self.describe(from)?.lost_in(&self.describe(to)?) {
                None => Ok(()),
                Some(what) => Err(io::Error::other(format!("{what} could not be kept"))),
            }
        }

        fn describe(&self, file: &File) -> io::Result<Description> {
            let meta = file.metadata()?;
            Ok(Description {
                owner: (meta.st_uid(), meta.st_gid()),
                mode: meta.st_mode(),
                flags: meta.st_flags() & !libc::UF_TRACKED,
                has_versions: meta.st_flags() & libc::UF_TRACKED != 0,
                modified: (meta.st_mtime(), meta.st_mtime_nsec()),
                created: (meta.st_birthtime(), meta.st_birthtime_nsec()),
                attributes: attributes(file)?,
                access_list: access_list(file)?,
            })
        }

        fn swap(&self, dir: BorrowedFd<'_>, a: &CStr, b: &CStr) -> io::Result<()> {
            let dir = dir.as_raw_fd();
            // SAFETY: `dir` is live and both names are NUL-terminated.
            check(unsafe {
                libc::renameatx_np(dir, a.as_ptr(), dir, b.as_ptr(), libc::RENAME_SWAP)
            })
        }
    }

    fn check(rc: libc::c_int) -> io::Result<()> {
        if rc == 0 {
            Ok(())
        } else {
            Err(io::Error::last_os_error())
        }
    }

    /// Writes again, byte for byte, each attribute that copyfile(3) changed:
    /// some macOS versions fill in a quarantine's date and drop the app that
    /// downloaded the file. What macOS still changes is found by the caller's
    /// comparison, and the copy then stays as it is.
    pub(in super::super) fn restore_attributes(from: &File, to: &File) -> io::Result<()> {
        let now = attributes(to)?;
        let mut wrong = attributes(from)?;
        wrong.retain(|name, value| now.get(name) != Some(value));
        if wrong.is_empty() {
            return Ok(());
        }
        // A read-only file refuses an attribute, even from its owner.
        let mode = to.metadata()?.permissions();
        to.set_permissions(Permissions::from_mode(0o600))?;
        for (name, value) in wrong {
            // SAFETY: the descriptor is live, the name NUL-terminated and
            // `value` holds the length passed.
            check(unsafe {
                libc::fsetxattr(
                    to.as_raw_fd(),
                    name.as_ptr(),
                    value.as_ptr().cast(),
                    value.len(),
                    0,
                    0,
                )
            })?;
        }
        to.set_permissions(mode)
    }

    fn attribute_list(common: u32) -> libc::attrlist {
        libc::attrlist {
            bitmapcount: libc::ATTR_BIT_MAP_COUNT,
            reserved: 0,
            commonattr: common,
            volattr: 0,
            dirattr: 0,
            fileattr: 0,
            forkattr: 0,
        }
    }

    fn set_common(file: &File, common: u32, values: &mut [libc::timespec]) -> io::Result<()> {
        let mut list = attribute_list(common);
        // SAFETY: both buffers outlive the call, and `values` holds exactly
        // the attributes `common` names, in bit order.
        check(unsafe {
            libc::fsetattrlist(
                file.as_raw_fd(),
                (&mut list as *mut libc::attrlist).cast(),
                values.as_mut_ptr().cast(),
                std::mem::size_of_val(values),
                0,
            )
        })
    }

    /// The creation date, then the modification date. The order in the
    /// buffer is the attributes' bit order.
    fn set_times(file: &File, meta: &Metadata) -> io::Result<()> {
        let time = |tv_sec, tv_nsec| libc::timespec { tv_sec, tv_nsec };
        set_common(
            file,
            libc::ATTR_CMN_CRTIME | libc::ATTR_CMN_MODTIME,
            &mut [
                time(meta.st_birthtime(), meta.st_birthtime_nsec()),
                time(meta.st_mtime(), meta.st_mtime_nsec()),
            ],
        )
    }

    fn set_date_added(file: &File, added: libc::timespec) -> io::Result<()> {
        set_common(file, libc::ATTR_CMN_ADDEDTIME, &mut [added])
    }

    pub(in super::super) fn date_added(file: &File) -> io::Result<libc::timespec> {
        #[repr(C, packed(4))]
        struct Reply {
            length: u32,
            added: libc::timespec,
        }
        let mut list = attribute_list(libc::ATTR_CMN_ADDEDTIME);
        let mut reply = Reply {
            length: 0,
            added: libc::timespec {
                tv_sec: 0,
                tv_nsec: 0,
            },
        };
        // SAFETY: both buffers outlive the call, which writes at most the
        // size passed; the reply is a length and one 4-byte aligned timespec.
        check(unsafe {
            libc::fgetattrlist(
                file.as_raw_fd(),
                (&mut list as *mut libc::attrlist).cast(),
                (&mut reply as *mut Reply).cast(),
                std::mem::size_of::<Reply>(),
                0,
            )
        })?;
        if reply.length as usize != std::mem::size_of::<Reply>() {
            return Err(io::Error::from_raw_os_error(libc::ENOTSUP));
        }
        Ok(reply.added)
    }

    /// Reads a value whose size is asked first, again when it grew between.
    fn sized(
        mut read: impl FnMut(*mut libc::c_void, usize) -> libc::ssize_t,
    ) -> io::Result<Vec<u8>> {
        for _ in 0..4 {
            let size = usize::try_from(read(std::ptr::null_mut(), 0))
                .map_err(|_| io::Error::last_os_error())?;
            if size == 0 {
                return Ok(Vec::new());
            }
            let mut buffer = vec![0u8; size];
            match usize::try_from(read(buffer.as_mut_ptr().cast(), size)) {
                Ok(n) => {
                    buffer.truncate(n);
                    return Ok(buffer);
                }
                Err(_) => {
                    let error = io::Error::last_os_error();
                    if error.raw_os_error() != Some(libc::ERANGE) {
                        return Err(error);
                    }
                }
            }
        }
        Err(io::Error::from_raw_os_error(libc::ERANGE))
    }

    /// Every attribute's name, with the ones that hold a compressed file.
    fn attribute_names(file: &File) -> io::Result<Vec<CString>> {
        // SAFETY: the descriptor is live and the call writes at most `size`.
        let list = sized(|at, size| unsafe {
            libc::flistxattr(
                file.as_raw_fd(),
                at.cast(),
                size,
                libc::XATTR_SHOWCOMPRESSION,
            )
        })?;
        Ok(names_in(&list))
    }

    fn names_in(list: &[u8]) -> Vec<CString> {
        list.split(|&b| b == 0)
            .filter(|name| !name.is_empty())
            .filter_map(|name| CString::new(name).ok())
            .collect()
    }

    /// Names and values, without the ones only macOS writes.
    pub(in super::super) fn attributes(file: &File) -> io::Result<BTreeMap<CString, Vec<u8>>> {
        attribute_names(file)?
            .into_iter()
            .filter(|name| !SYSTEM_ATTRIBUTES.contains(&name.to_bytes()))
            .map(|name| {
                // SAFETY: the descriptor is live, the name NUL-terminated and
                // the call writes at most `size`.
                let value = sized(|at, size| unsafe {
                    libc::fgetxattr(file.as_raw_fd(), name.as_ptr(), at, size, 0, 0)
                })?;
                Ok((name, value))
            })
            .collect()
    }

    /// The access list as text; `None` when the file has none.
    pub(in super::super) fn access_list(file: &File) -> io::Result<Option<String>> {
        // SAFETY: the descriptor is live; the result is freed below.
        let acl = unsafe { acl_get_fd_np(file.as_raw_fd(), ACL_TYPE_EXTENDED) };
        if acl.is_null() {
            let error = io::Error::last_os_error();
            return match error.raw_os_error() {
                Some(libc::ENOENT) => Ok(None),
                _ => Err(error),
            };
        }
        // SAFETY: `acl` is a live access list; the text is NUL-terminated.
        // Each is freed once, by the call that frees both kinds.
        unsafe {
            let text = acl_to_text(acl, std::ptr::null_mut());
            let read = if text.is_null() {
                Err(io::Error::last_os_error())
            } else {
                let owned = CStr::from_ptr(text).to_string_lossy().into_owned();
                acl_free(text.cast());
                Ok(Some(owned))
            };
            acl_free(acl);
            read
        }
    }

    /// Whether a cloud service syncs `path`: Foundation's answer, or a file
    /// provider's attribute on it or on a folder above it.
    fn is_synced(path: &Path) -> bool {
        is_ubiquitous(path) || path.ancestors().any(has_cloud_attribute)
    }

    fn has_cloud_attribute(path: &Path) -> bool {
        use std::os::unix::ffi::OsStrExt;
        let Ok(path) = CString::new(path.as_os_str().as_bytes()) else {
            return false;
        };
        // SAFETY: the path is NUL-terminated and the call writes at most
        // `size`; a symlink is read itself.
        let list = sized(|at, size| unsafe {
            libc::listxattr(path.as_ptr(), at.cast(), size, libc::XATTR_NOFOLLOW)
        });
        list.is_ok_and(|list| {
            list.split(|&b| b == 0)
                .any(|name| CLOUD_ATTRIBUTES.iter().any(|start| name.starts_with(start)))
        })
    }

    fn is_ubiquitous(path: &Path) -> bool {
        use objc2::rc::{autoreleasepool, Retained};
        use objc2::runtime::AnyObject;
        use objc2_foundation::{NSNumber, NSString, NSURLIsUbiquitousItemKey, NSURL};

        let Some(posix) = path.to_str() else {
            return false;
        };
        autoreleasepool(|_| {
            let url = NSURL::fileURLWithPath(&NSString::from_str(posix));
            let mut value: Option<Retained<AnyObject>> = None;
            // SAFETY: the key yields an `NSNumber`, which is how it is read
            // back; any other answer is ignored by the downcast.
            let asked =
                unsafe { url.getResourceValue_forKey_error(&mut value, NSURLIsUbiquitousItemKey) };
            asked.is_ok()
                && value
                    .and_then(|object| object.downcast::<NSNumber>().ok())
                    .is_some_and(|number| number.boolValue())
        })
    }
}

#[cfg(all(test, target_os = "macos"))]
pub(super) use apple::{access_list, attributes, date_added, restore_attributes};
