//! Group 1 (CP1) on generated MP4 and MKV fixtures: headers are real, the
//! bodies are padding, and the limits are 1 MB instead of 100 MB. Nothing
//! reads the real home.

use std::fs;
use std::io::Cursor;
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::time::SystemTime;

use bytes::Bytes;
use tempfile::TempDir;

use super::copies::{find_pairs, VideoEntry};
use super::last_used::NoLastUsed;
use super::video_facts::read_video_facts;
use super::*;

const MB: usize = 1 << 20;

struct Clip {
    ms: u64,
    width: u16,
    height: u16,
    audio: u32,
    megabytes: usize,
    /// What the picture data is filled with: another value is another picture.
    picture: u8,
}

impl Clip {
    fn new(ms: u64) -> Self {
        Self {
            ms,
            width: 1920,
            height: 1080,
            audio: 1,
            megabytes: 2,
            picture: 9,
        }
    }
    fn audio(mut self, tracks: u32) -> Self {
        self.audio = tracks;
        self
    }
    fn picture(mut self, picture: u8) -> Self {
        self.picture = picture;
        self
    }
    fn megabytes(mut self, megabytes: usize) -> Self {
        self.megabytes = megabytes;
        self
    }
}

fn mp4_bytes(clip: &Clip) -> Vec<u8> {
    use mp4::{
        AacConfig, AvcConfig, MediaConfig, Mp4Config, Mp4Sample, Mp4Writer, TrackConfig, TrackType,
    };
    let config = Mp4Config {
        major_brand: "isom".parse().unwrap(),
        minor_version: 512,
        compatible_brands: vec!["isom".parse().unwrap()],
        timescale: 1000,
    };
    let mut writer = Mp4Writer::write_start(Cursor::new(Vec::new()), &config).unwrap();
    writer
        .add_track(&TrackConfig {
            track_type: TrackType::Video,
            timescale: 1000,
            language: "und".into(),
            media_conf: MediaConfig::AvcConfig(AvcConfig {
                width: clip.width,
                height: clip.height,
                seq_param_set: vec![0x67, 0x42, 0x00, 0x1f],
                pic_param_set: vec![0x68, 0xce, 0x3c, 0x80],
            }),
        })
        .unwrap();
    let sample = |bytes: Vec<u8>| Mp4Sample {
        start_time: 0,
        duration: clip.ms as u32,
        rendering_offset: 0,
        is_sync: true,
        bytes: Bytes::from(bytes),
    };
    writer
        .write_sample(1, &sample(vec![clip.picture; clip.megabytes * MB]))
        .unwrap();
    for track in 0..clip.audio {
        writer
            .add_track(&TrackConfig {
                track_type: TrackType::Audio,
                timescale: 1000,
                language: "und".into(),
                media_conf: MediaConfig::AacConfig(AacConfig::default()),
            })
            .unwrap();
        writer
            .write_sample(track + 2, &sample(vec![1u8; 16]))
            .unwrap();
    }
    writer.write_end().unwrap();
    writer.into_writer().into_inner()
}

fn element(id: &[u8], body: &[u8]) -> Vec<u8> {
    let mut out = id.to_vec();
    out.push(0x01);
    out.extend_from_slice(&(body.len() as u64).to_be_bytes()[1..]);
    out.extend_from_slice(body);
    out
}

fn number(id: &[u8], value: u64) -> Vec<u8> {
    element(id, &value.to_be_bytes())
}

/// An MKV with real EBML headers; `duration` is left out when `None`.
fn mkv_bytes(clip: &Clip, with_duration: bool) -> Vec<u8> {
    let mut info = number(&[0x2A, 0xD7, 0xB1], 1_000_000);
    if with_duration {
        info.extend(element(&[0x44, 0x89], &(clip.ms as f64).to_be_bytes()));
    }
    let mut video = number(&[0xD7], 1);
    video.extend(number(&[0x73, 0xC5], 1));
    video.extend(number(&[0x83], 1));
    let mut picture = number(&[0xB0], u64::from(clip.width));
    picture.extend(number(&[0xBA], u64::from(clip.height)));
    video.extend(element(&[0xE0], &picture));
    let mut tracks = element(&[0xAE], &video);
    for n in 0..clip.audio {
        let mut audio = number(&[0xD7], u64::from(n) + 2);
        audio.extend(number(&[0x73, 0xC5], u64::from(n) + 2));
        audio.extend(number(&[0x83], 2));
        audio.extend(element(
            &[0xE1],
            &element(&[0xB5], &48_000f64.to_be_bytes()),
        ));
        tracks.extend(element(&[0xAE], &audio));
    }
    let mut segment = element(&[0x15, 0x49, 0xA9, 0x66], &info);
    segment.extend(element(&[0x16, 0x54, 0xAE, 0x6B], &tracks));
    segment.extend(element(&[0xEC], &vec![0u8; clip.megabytes * MB]));
    let mut file = element(
        &[0x1A, 0x45, 0xDF, 0xA3],
        &element(&[0x42, 0x82], b"matroska"),
    );
    file.extend(element(&[0x18, 0x53, 0x80, 0x67], &segment));
    file
}

struct Home {
    _dir: TempDir,
    root: PathBuf,
}

impl Home {
    fn new() -> Self {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap().join("home");
        fs::create_dir_all(&root).unwrap();
        Self { _dir: dir, root }
    }

    fn put(&self, relative: &str, bytes: &[u8]) -> PathBuf {
        let path = self.root.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, bytes).unwrap();
        path
    }

    fn mp4(&self, relative: &str, clip: Clip) -> PathBuf {
        self.put(relative, &mp4_bytes(&clip))
    }

    fn mkv(&self, relative: &str, clip: Clip) -> PathBuf {
        self.put(relative, &mkv_bytes(&clip, true))
    }

    fn scan_with(&self, copy_min_bytes: u64) -> HomeScan {
        let claimed = Default::default();
        scan_home(
            &HomeWalk {
                left_out: &Default::default(),
                home: &self.root,
                limits: Limits {
                    copy_min_bytes,
                    only_copy_min_bytes: MB as u64,
                    other_min_bytes: MB as u64,
                    other_min_age_days: 90,
                    old_downloads_days: Some(30),
                    owned_min_bytes: MB as u64,
                    cloud_min_bytes: MB as u64,
                },
                last_used: &NoLastUsed,
                repos: None,
                media_libraries: false,
                compare: None,
                now: SystemTime::now(),
                claimed: &claimed,
            },
            None,
            None,
        )
    }

    fn scan(&self) -> HomeScan {
        self.scan_with(MB as u64)
    }
}

fn copies(scan: &HomeScan) -> Vec<&LargeFile> {
    scan.files
        .iter()
        .filter(|f| f.group == Group::Copies)
        .collect()
}

fn only_copies(scan: &HomeScan) -> Vec<PathBuf> {
    scan.files
        .iter()
        .filter(|f| f.group == Group::OnlyCopy)
        .map(|f| f.path.clone())
        .collect()
}

#[test]
fn the_fixtures_read_back_with_their_facts() {
    let home = Home::new();
    let mp4 = home.mp4("a.mp4", Clip::new(1_195_300).audio(2));
    let mkv = home.mkv("a.mkv", Clip::new(995_333));
    let facts = read_video_facts(&mp4).unwrap();
    assert_eq!(
        (
            facts.duration_ms,
            facts.width,
            facts.height,
            facts.audio_tracks
        ),
        (1_195_300, 1920, 1080, 2)
    );
    let facts = read_video_facts(&mkv).unwrap();
    assert_eq!(
        (
            facts.duration_ms,
            facts.width,
            facts.height,
            facts.audio_tracks
        ),
        (995_333, 1920, 1080, 1)
    );
}

#[test]
fn the_same_bytes_twice_are_a_copy_and_one_file_stays() {
    let home = Home::new();
    let stays = home.mp4("Backup/2025-07-13 11-57-38.mp4", Clip::new(1_195_300));
    let goes = home.mp4("Raw/2025-07-13 11-57-38.mp4", Clip::new(1_195_300));
    let scan = home.scan();
    let rows = copies(&scan);
    assert_eq!(rows.len(), 1);
    let row = rows[0];
    assert_eq!(row.path, goes);
    assert_eq!(row.name, "2025-07-13 11-57-38");
    let copy = row.copy.as_ref().unwrap();
    assert_eq!(copy.keeper, stays);
    assert_eq!(copy.keep_rule, KeepRule::Either);
    assert_eq!(copy.facts.unwrap().duration_ms, 1_195_300);
    assert_eq!(copy.keeper_duration_ms, Some(1_195_300));
    assert!(row.frees.bytes >= 2 * MB as u64);
    // The row leaves "Only copy"; the file that stays remains there.
    assert_eq!(only_copies(&scan), vec![stays]);
}

/// Cameras restart their numbering: two recordings can share a name, a length,
/// a picture size and even a file size. Both are the only copy of themselves.
#[test]
fn two_recordings_with_the_same_name_and_headers_are_not_copies() {
    let home = Home::new();
    let first = home.mp4("Trip/100GOPRO/GX010001.mp4", Clip::new(10_000).picture(1));
    let second = home.mp4("Trip/101GOPRO/GX010001.mp4", Clip::new(10_000).picture(2));
    assert_eq!(
        fs::metadata(&first).unwrap().len(),
        fs::metadata(&second).unwrap().len()
    );
    let scan = home.scan();
    assert!(copies(&scan).is_empty());
    let mut only = only_copies(&scan);
    only.sort();
    assert_eq!(only, vec![first, second]);
}

/// One byte in the last chunk is a difference too.
#[test]
fn a_difference_at_the_end_is_found() {
    let home = Home::new();
    let bytes = mp4_bytes(&Clip::new(10_000).megabytes(3));
    home.put("Raw/end.mp4", &bytes);
    let mut other = bytes;
    // Inside the last audio sample's box data, never a header the facts read.
    let at = other.windows(16).rposition(|w| w == [1u8; 16]).unwrap() + 15;
    other[at] = 2;
    home.put("Backup/end.mp4", &other);
    assert!(copies(&home.scan()).is_empty());
}

/// A smaller export beside its master matches in every header fact.
#[test]
fn a_file_of_another_size_or_kind_is_never_a_copy() {
    let home = Home::new();
    home.mp4("Raw/export.mp4", Clip::new(10_000).megabytes(1));
    home.mp4("Masters/export.mov", Clip::new(10_000).megabytes(3));
    home.mp4("Raw/obs.mp4", Clip::new(10_000));
    home.mkv("Backup_MKV/obs.mkv", Clip::new(10_000));
    assert!(copies(&home.scan()).is_empty());
}

#[test]
fn an_unreadable_or_durationless_file_is_never_a_copy() {
    let home = Home::new();
    let broken = vec![5u8; 2 * MB];
    let open = mkv_bytes(&Clip::new(10_000), false);
    for folder in ["Raw", "Backup"] {
        home.put(&format!("{folder}/broken.mkv"), &broken);
        home.put(&format!("{folder}/open.mkv"), &open);
    }
    assert!(read_video_facts(&home.root.join("Backup/open.mkv")).is_none());
    assert!(copies(&home.scan()).is_empty());
}

#[test]
fn the_same_stem_in_unrelated_folders_is_not_a_pair() {
    let home = Home::new();
    home.mp4("Work/Raw/talk.mp4", Clip::new(10_000));
    home.mp4("Play/Backup/talk.mp4", Clip::new(10_000));
    home.mp4("Deep/a/b/talk.mp4", Clip::new(10_000));
    home.mp4("Deep/a/talk.mp4", Clip::new(10_000));
    assert!(copies(&home.scan()).is_empty());
}

#[test]
fn the_mp4_stays_then_the_mov_then_the_first_path() {
    let home = Home::new();
    let clip = || Clip::new(10_000);
    let mp4 = home.mp4("Raw/a.mp4", clip());
    let mov = home.mp4("Backup/a.mov", clip());
    let kept_mov = home.mp4("Raw/b.mov", clip());
    let m4v = home.mp4("Backup/b.m4v", clip());
    let first = home.mkv("Backup/c.mkv", clip());
    let second = home.mkv("Raw/c.mkv", clip());
    let third = home.mkv("Third/c.mkv", clip());
    let scan = home.scan();
    let rows: Vec<_> = copies(&scan)
        .into_iter()
        .map(|f| {
            let copy = f.copy.as_ref().unwrap();
            (f.path.clone(), copy.keeper.clone(), copy.keep_rule)
        })
        .collect();
    assert_eq!(rows.len(), 4);
    for expected in [
        (mov, mp4, KeepRule::Mp4),
        (m4v, kept_mov, KeepRule::Mov),
        (second, first.clone(), KeepRule::Either),
        (third, first, KeepRule::Either),
    ] {
        assert!(rows.contains(&expected), "{expected:?} in {rows:?}");
    }
}

#[test]
fn a_row_under_the_size_floor_is_not_offered() {
    let home = Home::new();
    home.mp4("Raw/s.mp4", Clip::new(10_000));
    home.mp4("Backup/s.mp4", Clip::new(10_000));
    assert!(copies(&home.scan_with(10 * MB as u64)).is_empty());
}

fn entry(path: &Path) -> VideoEntry {
    let meta = fs::symlink_metadata(path).unwrap();
    VideoEntry {
        path: path.to_path_buf(),
        bytes: meta.len(),
        fingerprint: PathFingerprint::of(&meta),
    }
}

#[test]
fn nothing_is_paired_without_a_finished_reading() {
    let home = Home::new();
    let a = entry(&home.mp4("Raw/x.mp4", Clip::new(10_000)));
    let b = entry(&home.mp4("Backup/x.mp4", Clip::new(10_000)));
    let videos = [a.clone(), b.clone()];
    let any = |_: &Path| true;
    assert_eq!(find_pairs(&videos, &any, None).len(), 1);
    // Stopped before the end.
    let stop = AtomicBool::new(true);
    assert!(find_pairs(&videos, &any, Some(&stop)).is_empty());
    // Not worth offering, so not read either.
    assert!(find_pairs(&videos, &|_| false, None).is_empty());
    // Replaced since the walk, by the same bytes: no longer the file it saw.
    let bytes = fs::read(&a.path).unwrap();
    fs::rename(&a.path, home.root.join("Raw/moved.mp4")).unwrap();
    fs::write(&a.path, bytes).unwrap();
    assert!(find_pairs(&videos, &any, None).is_empty());
}

#[test]
fn a_clone_that_frees_nothing_is_not_offered_as_a_copy() {
    let home = Home::new();
    let mp4 = home.mp4("Raw/c.mp4", Clip::new(10_000));
    let twin = home.root.join("Backup/c.mp4");
    fs::create_dir_all(twin.parent().unwrap()).unwrap();
    if !clone_file(&mp4, &twin) {
        return;
    }
    assert!(copies(&home.scan()).is_empty());
}

#[cfg(target_os = "macos")]
fn clone_file(from: &Path, to: &Path) -> bool {
    use std::ffi::CString;
    use std::os::unix::ffi::OsStrExt;
    let from = CString::new(from.as_os_str().as_bytes()).unwrap();
    let to = CString::new(to.as_os_str().as_bytes()).unwrap();
    // SAFETY: valid NUL-terminated paths for the duration of the call.
    unsafe { libc::clonefile(from.as_ptr(), to.as_ptr(), 0) == 0 }
}

#[cfg(not(target_os = "macos"))]
fn clone_file(_: &Path, _: &Path) -> bool {
    false
}

/// Sets the declared size of the first element that starts with `id`.
fn declare_size(bytes: &mut [u8], id: &[u8], size: u64) {
    let at = bytes.windows(id.len()).position(|w| w == id).unwrap() + id.len();
    assert_eq!(bytes[at], 0x01, "an 8-byte size");
    bytes[at + 1..at + 8].copy_from_slice(&size.to_be_bytes()[1..]);
}

#[test]
fn a_damaged_mkv_has_no_facts_and_never_reaches_the_allocator() {
    let home = Home::new();
    let clip = || Clip::new(995_333);
    // Info claims 2^48 bytes (the crate reads children until the file ends).
    let mut bytes = mkv_bytes(&clip(), true);
    declare_size(&mut bytes, &[0x15, 0x49, 0xA9, 0x66], 1 << 48);
    assert!(read_video_facts(&home.put("big-info.mkv", &bytes)).is_none());
    // A string element inside Tracks (CodecID, 0x86 in place of TrackType)
    // claims 2^48: unguarded, the crate allocates a leaf's declared size and
    // the failed allocation aborts the process.
    let mut bytes = mkv_bytes(&clip(), true);
    let at = bytes
        .windows(9)
        .position(|w| w == [0x83, 0x01, 0, 0, 0, 0, 0, 0, 0x08])
        .unwrap();
    bytes[at] = 0x86;
    bytes[at + 2..at + 9].copy_from_slice(&(1u64 << 48).to_be_bytes()[1..]);
    assert!(read_video_facts(&home.put("big-leaf.mkv", &bytes)).is_none());
    // Cut off inside the header part.
    let bytes = mkv_bytes(&clip(), true);
    assert!(read_video_facts(&home.put("cut.mkv", &bytes[..80])).is_none());
    // And the intact file still reads.
    assert!(read_video_facts(&home.mkv("fine.mkv", clip())).is_some());
}

#[test]
fn an_mp4_with_a_box_larger_than_the_file_has_no_facts() {
    let home = Home::new();
    let mut bytes = mp4_bytes(&Clip::new(1_195_300));
    // `moov`'s 32-bit size becomes enormous (the crate checks it against the file).
    let at = bytes.windows(4).position(|w| w == b"moov").unwrap() - 4;
    bytes[at..at + 4].copy_from_slice(&u32::MAX.to_be_bytes());
    assert!(read_video_facts(&home.put("big-box.mp4", &bytes)).is_none());
    // A 64-bit size too.
    let mut bytes = mp4_bytes(&Clip::new(1_195_300));
    let at = bytes.windows(4).position(|w| w == b"moov").unwrap() - 4;
    bytes.splice(at..at + 4, [0, 0, 0, 1]);
    bytes.splice(at + 8..at + 8, (1u64 << 48).to_be_bytes());
    assert!(read_video_facts(&home.put("big-box64.mp4", &bytes)).is_none());
}

/// A folder reached under two spellings shows one file twice.
#[test]
fn one_file_met_twice_is_no_copy_of_itself() {
    let home = Home::new();
    let first = home.mp4("Raw/talk.mp4", Clip::new(10_000));
    let again = home.root.join("raw2/talk.mp4");
    fs::create_dir_all(again.parent().unwrap()).unwrap();
    fs::hard_link(&first, &again).unwrap();
    let seen = [first, again].map(|path| {
        let meta = fs::symlink_metadata(&path).unwrap();
        VideoEntry {
            bytes: meta.len(),
            fingerprint: PathFingerprint::of(&meta),
            path,
        }
    });
    assert!(find_pairs(&seen, &|_| true, None).is_empty());
}
