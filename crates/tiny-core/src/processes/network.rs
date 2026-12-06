//! Whole-machine network throughput: bytes received and sent per second over the Mac's
//! ports and AirDrop links, from the kernel's interface counters.
//! There is no per-process figure here; macOS has no public API for one.

#[cfg(target_os = "macos")]
use std::collections::HashMap;
use std::time::{Duration, Instant};

#[cfg(not(target_os = "macos"))]
use sysinfo::Networks;

/// Interfaces whose bytes count: Ethernet, Wi-Fi and Thunderbolt ports (`en*`) and AirDrop
/// links (`awdl*`, `llw*`). Loopback, tunnels (`utun*`) and bridges stay out, so bytes that
/// also cross a port are not counted twice.
pub const COUNTED_INTERFACE_PREFIXES: [&str; 3] = ["en", "awdl", "llw"];

/// Two readings closer than this would divide a few bytes by a few milliseconds.
const MINIMUM_INTERVAL: Duration = sysinfo::MINIMUM_CPU_UPDATE_INTERVAL;

/// Bytes per second since the previous sample, summed over the counted interfaces.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct NetworkThroughput {
    pub received_bytes_per_second: u64,
    pub sent_bytes_per_second: u64,
}

/// One sample's result. `throughput` is `None` while the first sample sets the baseline
/// (`warming_up`) and when no counted interface could be read (not warming up: unavailable).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct NetworkReading {
    pub throughput: Option<NetworkThroughput>,
    pub warming_up: bool,
}

/// Keeps the previous counters, so each sample is a rate since the one before.
pub struct NetworkCounters {
    #[cfg(not(target_os = "macos"))]
    networks: Networks,
    #[cfg(target_os = "macos")]
    buffer: Vec<u8>,
    #[cfg(target_os = "macos")]
    previous_totals: HashMap<u16, (u64, u64)>,
    last_sample: Option<Instant>,
    last: NetworkReading,
}

impl Default for NetworkCounters {
    fn default() -> Self {
        Self::new()
    }
}

impl NetworkCounters {
    pub fn new() -> Self {
        Self {
            #[cfg(not(target_os = "macos"))]
            networks: Networks::new(),
            #[cfg(target_os = "macos")]
            buffer: Vec::new(),
            #[cfg(target_os = "macos")]
            previous_totals: HashMap::new(),
            last_sample: None,
            last: NetworkReading::default(),
        }
    }

    /// Reads the counters once. A sample sooner than `MINIMUM_INTERVAL` after the previous
    /// one repeats the previous reading instead of measuring a sliver.
    pub fn sample(&mut self) -> NetworkReading {
        let now = Instant::now();
        if let Some(previous) = self.last_sample {
            if now.duration_since(previous) < MINIMUM_INTERVAL {
                return self.last;
            }
        }
        let elapsed = self
            .last_sample
            .map(|previous| now.duration_since(previous));
        self.last_sample = Some(now);
        let counted = self.sample_deltas();
        self.last = match (counted, elapsed) {
            (None, _) => NetworkReading::default(),
            (Some(_), None) => NetworkReading {
                throughput: None,
                warming_up: true,
            },
            (Some((received, sent)), Some(elapsed)) => NetworkReading {
                throughput: Some(throughput(received, sent, elapsed)),
                warming_up: false,
            },
        };
        self.last
    }

    #[cfg(not(target_os = "macos"))]
    fn sample_deltas(&mut self) -> Option<(u64, u64)> {
        self.networks.refresh_list();
        self.networks.iter().filter(|(name, _)| counts(name)).fold(
            None,
            |sum: Option<(u64, u64)>, (_, data)| {
                let (received, sent) = sum.unwrap_or_default();
                Some((
                    received.saturating_add(data.received()),
                    sent.saturating_add(data.transmitted()),
                ))
            },
        )
    }

    /// Reads all counted macOS interface byte totals in one `sysctl(NET_RT_IFLIST2)` call,
    /// extracting each interface name from the inline `sockaddr_dl` instead of calling
    /// `if_indextoname` (which runs two `getifaddrs` `sysctl`s per interface).
    #[cfg(target_os = "macos")]
    fn sample_deltas(&mut self) -> Option<(u64, u64)> {
        let len = read_iflist2(&mut self.buffer)?;
        let current = parse_counted_iflist2(&self.buffer[..len]);
        accumulate_interface_deltas(&mut self.previous_totals, &current)
    }
}

/// Computes summed `(received_delta, sent_delta)` across counted interfaces and updates
/// `previous_totals` in place. Newly seen interfaces seed their baseline without adding
/// historical bytes to the current interval.
#[cfg(any(target_os = "macos", test))]
fn accumulate_interface_deltas(
    previous_totals: &mut HashMap<u16, (u64, u64)>,
    current: &[(u16, u64, u64)],
) -> Option<(u64, u64)> {
    if current.is_empty() {
        previous_totals.clear();
        return None;
    }
    let mut next_totals = HashMap::with_capacity(current.len());
    let mut received_delta = 0u64;
    let mut sent_delta = 0u64;
    for &(index, in_bytes, out_bytes) in current {
        if let Some(&(prev_in, prev_out)) = previous_totals.get(&index) {
            received_delta = received_delta.saturating_add(in_bytes.saturating_sub(prev_in));
            sent_delta = sent_delta.saturating_add(out_bytes.saturating_sub(prev_out));
        }
        next_totals.insert(index, (in_bytes, out_bytes));
    }
    *previous_totals = next_totals;
    Some((received_delta, sent_delta))
}

#[cfg(target_os = "macos")]
fn read_iflist2(buffer: &mut Vec<u8>) -> Option<usize> {
    let mut mib = [libc::CTL_NET, libc::PF_ROUTE, 0, 0, libc::NET_RT_IFLIST2, 0];
    for _ in 0..2 {
        if buffer.is_empty() {
            let mut required: libc::size_t = 0;
            // SAFETY: passing null oldp queries the required byte length for `NET_RT_IFLIST2`.
            let rc = unsafe {
                libc::sysctl(
                    mib.as_mut_ptr(),
                    mib.len() as libc::c_uint,
                    std::ptr::null_mut(),
                    &mut required,
                    std::ptr::null_mut(),
                    0,
                )
            };
            if rc != 0 || required == 0 {
                return None;
            }
            buffer.resize(required.saturating_add(required / 4).max(4096), 0);
        }
        let mut len: libc::size_t = buffer.len();
        // SAFETY: `buffer` has `len` writable bytes for `NET_RT_IFLIST2`.
        let rc = unsafe {
            libc::sysctl(
                mib.as_mut_ptr(),
                mib.len() as libc::c_uint,
                buffer.as_mut_ptr().cast(),
                &mut len,
                std::ptr::null_mut(),
                0,
            )
        };
        if rc == 0 {
            return Some(len.min(buffer.len()));
        }
        let err = std::io::Error::last_os_error().raw_os_error();
        if err == Some(libc::ENOMEM) {
            buffer.clear();
            continue;
        }
        return None;
    }
    None
}

/// Extracts `(ifm_index, ifi_ibytes, ifi_obytes)` for every counted interface in a raw
/// `NET_RT_IFLIST2` sysctl buffer.
#[cfg(target_os = "macos")]
fn parse_counted_iflist2(bytes: &[u8]) -> Vec<(u16, u64, u64)> {
    let hdr_size = std::mem::size_of::<libc::if_msghdr2>();
    let sdl_name_offset = std::mem::offset_of!(libc::sockaddr_dl, sdl_data);
    let mut offset = 0usize;
    let mut out = Vec::new();
    while offset.saturating_add(4) <= bytes.len() {
        let msg_len = u16::from_ne_bytes([bytes[offset], bytes[offset + 1]]) as usize;
        if msg_len < 4 || offset.saturating_add(msg_len) > bytes.len() {
            break;
        }
        let msg_type = bytes[offset + 3];
        if msg_type == libc::RTM_IFINFO2 as u8 && msg_len >= hdr_size {
            // SAFETY: `offset + hdr_size <= bytes.len()` and `if_msghdr2` is POD.
            let ifm: libc::if_msghdr2 =
                unsafe { std::ptr::read_unaligned(bytes.as_ptr().add(offset).cast()) };
            if (ifm.ifm_addrs & libc::RTA_IFP) != 0 && (ifm.ifm_addrs & (libc::RTA_IFP - 1)) == 0 {
                let sdl_start = offset + hdr_size;
                let sdl_end = offset + msg_len;
                if sdl_start.saturating_add(sdl_name_offset) <= sdl_end {
                    let sdl_family = bytes[sdl_start + 1];
                    let sdl_nlen = bytes[sdl_start + 5] as usize;
                    let name_start = sdl_start + sdl_name_offset;
                    if sdl_family == libc::AF_LINK as u8
                        && sdl_nlen > 0
                        && name_start.saturating_add(sdl_nlen) <= sdl_end
                    {
                        let name_bytes = &bytes[name_start..name_start + sdl_nlen];
                        if let Ok(name) = std::str::from_utf8(name_bytes) {
                            if counts(name) {
                                out.push((
                                    ifm.ifm_index,
                                    ifm.ifm_data.ifi_ibytes,
                                    ifm.ifm_data.ifi_obytes,
                                ));
                            }
                        }
                    }
                }
            }
        }
        offset += msg_len;
    }
    out
}

/// Whether an interface's bytes count toward the whole-machine figure.
pub fn counts(interface: &str) -> bool {
    COUNTED_INTERFACE_PREFIXES
        .iter()
        .any(|prefix| interface.starts_with(prefix))
}

fn throughput(received: u64, sent: u64, elapsed: Duration) -> NetworkThroughput {
    let per_second = |bytes: u64| (bytes as f64 / elapsed.as_secs_f64()).round() as u64;
    NetworkThroughput {
        received_bytes_per_second: per_second(received),
        sent_bytes_per_second: per_second(sent),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ports_and_airdrop_count_but_loopback_tunnels_and_bridges_do_not() {
        for name in ["en0", "en5", "awdl0", "llw0"] {
            assert!(counts(name), "{name}");
        }
        for name in [
            "lo0",
            "utun3",
            "bridge100",
            "gif0",
            "stf0",
            "ap1",
            "anpi0",
            "vmenet0",
        ] {
            assert!(!counts(name), "{name}");
        }
    }

    #[test]
    fn throughput_divides_bytes_by_the_elapsed_time() {
        let rate = throughput(4_000, 1_000, Duration::from_millis(2_000));
        assert_eq!(rate.received_bytes_per_second, 2_000);
        assert_eq!(rate.sent_bytes_per_second, 500);
    }

    #[test]
    fn interface_deltas_ignore_new_baselines_and_saturate_resets() {
        let mut prev = HashMap::new();
        assert_eq!(
            accumulate_interface_deltas(&mut prev, &[(1, 1000, 500), (2, 200, 100)]),
            Some((0, 0))
        );
        // Existing interfaces advance; a newly plugged interface (index 3) seeds without spiking.
        assert_eq!(
            accumulate_interface_deltas(
                &mut prev,
                &[(1, 1400, 650), (2, 50, 120), (3, 9_000_000, 9_000_000)]
            ),
            Some((400, 170))
        );
        assert_eq!(accumulate_interface_deltas(&mut prev, &[]), None);
        assert!(prev.is_empty());
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn first_sample_is_warming_up_and_the_next_is_a_rate() {
        let mut counters = NetworkCounters::new();
        let first = counters.sample();
        assert!(first.warming_up && first.throughput.is_none());
        std::thread::sleep(MINIMUM_INTERVAL);
        let next = counters.sample();
        assert!(!next.warming_up);
        assert!(next.throughput.is_some(), "a Mac always has an en* port");
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn direct_iflist2_matches_sysinfo_counted_interfaces() {
        let mut buf = Vec::new();
        let len = read_iflist2(&mut buf).expect("NET_RT_IFLIST2 succeeds");
        let direct = parse_counted_iflist2(&buf[..len]);
        let sys = sysinfo::Networks::new_with_refreshed_list();
        let sys_count = sys.iter().filter(|(name, _)| counts(name)).count();
        assert!(
            !direct.is_empty(),
            "expected at least one counted macOS interface"
        );
        assert_eq!(
            direct.len(),
            sys_count,
            "direct NET_RT_IFLIST2 interface count should match sysinfo"
        );
    }

    #[test]
    fn a_sample_too_soon_repeats_the_previous_reading() {
        let mut counters = NetworkCounters::new();
        let first = counters.sample();
        assert_eq!(counters.sample(), first);
    }
}
