//! Keeps this process from downloading what lies only in iCloud. Reading a
//! file, or listing a folder, whose contents iCloud took off this Mac makes
//! macOS download it, unasked. A walk skips what it sees marked so, but a file
//! can lose its contents between the walk and the read; on a thread that
//! holds this policy such a read fails instead (`EDEADLK`).

/// The policy for the current thread, until dropped.
pub(crate) struct NoDownloads {
    #[cfg(target_os = "macos")]
    before: libc::c_int,
    /// Tied to the thread that made it.
    _thread: std::marker::PhantomData<*const ()>,
}

#[cfg(target_os = "macos")]
mod policy {
    // Missing from the libc crate; values from <sys/resource.h>.
    pub const DATALESS_FILES: libc::c_int = 3;
    pub const THREAD: libc::c_int = 1;
    pub const DEFAULT: libc::c_int = 0;
    pub const OFF: libc::c_int = 1;

    extern "C" {
        pub fn getiopolicy_np(kind: libc::c_int, scope: libc::c_int) -> libc::c_int;
        pub fn setiopolicy_np(
            kind: libc::c_int,
            scope: libc::c_int,
            policy: libc::c_int,
        ) -> libc::c_int;
    }
}

impl NoDownloads {
    /// `None` when macOS refuses the policy: then nothing keeps a read from
    /// downloading.
    #[cfg(target_os = "macos")]
    pub(crate) fn on_this_thread() -> Option<Self> {
        // SAFETY: both calls take plain integers and touch only this
        // thread's own policy.
        unsafe {
            let before = policy::getiopolicy_np(policy::DATALESS_FILES, policy::THREAD);
            let set = policy::setiopolicy_np(policy::DATALESS_FILES, policy::THREAD, policy::OFF);
            (set == 0).then_some(Self {
                before: before.max(policy::DEFAULT),
                _thread: std::marker::PhantomData,
            })
        }
    }

    #[cfg(not(target_os = "macos"))]
    pub(crate) fn on_this_thread() -> Option<Self> {
        Some(Self {
            _thread: std::marker::PhantomData,
        })
    }

    /// For a thread that keeps the policy until it ends.
    pub(crate) fn for_good(self) {
        std::mem::forget(self);
    }
}

#[cfg(target_os = "macos")]
impl Drop for NoDownloads {
    fn drop(&mut self) {
        // SAFETY: as above.
        unsafe {
            policy::setiopolicy_np(policy::DATALESS_FILES, policy::THREAD, self.before);
        }
    }
}

#[cfg(all(test, target_os = "macos"))]
mod tests {
    use super::*;

    fn now() -> libc::c_int {
        // SAFETY: reads this thread's own policy.
        unsafe { policy::getiopolicy_np(policy::DATALESS_FILES, policy::THREAD) }
    }

    #[test]
    fn the_policy_holds_until_dropped_and_only_on_its_thread() {
        let before = now();
        let held = NoDownloads::on_this_thread().unwrap();
        assert_eq!(now(), policy::OFF);
        assert_ne!(std::thread::spawn(now).join().unwrap(), policy::OFF);
        drop(held);
        assert_eq!(now(), before);
    }
}
