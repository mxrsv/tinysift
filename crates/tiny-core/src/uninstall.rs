mod checked;
mod family;
mod gone;
mod named;
mod ownership;

pub use checked::{
    build_checked_plan, execute_checked_leftovers, execute_checked_uninstall, CheckedItem,
    CheckedLeftovers, CheckedPlan, ItemResult, LeftoversContext, StillGone, StopReason,
    UninstallContext, UninstallRefusal, UninstallReport,
};
pub use gone::{
    find_gone_apps, present_apps, GoneApp, GoneApps, GoneItem, PresentApps, UnsureLeftovers,
    UnsureWhy, IDLE_DAYS,
};
pub use named::{LeftoverClaims, NAMED_KEPT_REASON};
pub use ownership::{doubt_reason, valid_bundle_id, Consent, LeftoverClass, Ownership};

use crate::engine_error;
use crate::error::{Context, Result};
use crate::options::{SortBy, UninstallOptions as UninstallOpts};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::OnceLock;

/// The installed-app folder both the CLI and the desktop list.
pub const APPLICATIONS_DIR: &str = "/Applications";

/// The folders of the apps that come with macOS.
pub const SYSTEM_APP_DIRS: [&str; 2] = ["/System/Applications", "/System/Applications/Utilities"];
const SYSTEM_BUNDLE_PREFIX: &str = "com.apple.";

/// Apple-managed apps that may appear in /Applications across macOS versions.
/// Used as a fallback guard when CFBundleIdentifier cannot be read (e.g.
/// `defaults` fails inside a sandbox). Match is case-insensitive against
/// the .app file stem.
const SYSTEM_APP_NAMES: &[&str] = &[
    "Safari",
    "Mail",
    "Messages",
    "FaceTime",
    "Calendar",
    "Contacts",
    "Reminders",
    "Notes",
    "Maps",
    "Photos",
    "Music",
    "Podcasts",
    "TV",
    "News",
    "Stocks",
    "Voice Memos",
    "Home",
    "Find My",
    "Books",
    "Calculator",
    "Chess",
    "Dictionary",
    "Image Capture",
    "Photo Booth",
    "Preview",
    "QuickTime Player",
    "Stickies",
    "TextEdit",
    "Time Machine",
    "App Store",
    "System Preferences",
    "System Settings",
    "Siri",
    "Mission Control",
    "Launchpad",
    "Utilities",
    "Automator",
    "Font Book",
    "Migration Assistant",
];

fn is_known_system_app_name(name: &str) -> bool {
    SYSTEM_APP_NAMES
        .iter()
        .any(|sys| sys.eq_ignore_ascii_case(name))
}

// ---------- Data types ----------

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppEntry {
    pub name: String,
    pub path: PathBuf,
    pub bundle_id: Option<String>,
    pub size: u64,
    pub last_used_days: Option<u64>,
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Plan {
    pub app: AppEntry,
    pub items: Vec<RemovalItem>,
    pub blocked: Option<String>,
}

#[derive(Debug, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RemovalItem {
    pub path: PathBuf,
    pub size: u64,
    pub kind: ItemKind,
    pub ownership: Ownership,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ItemKind {
    AppBundle,
    Leftover,
}

impl Plan {
    /// Size of everything an explicit selection may remove. Report-only and
    /// uncertain items are listed but never counted.
    pub fn total_size(&self) -> u64 {
        self.items_for(Consent::Explicit).map(|i| i.size).sum()
    }

    /// Items an action taken with `consent` may touch (O2/O5).
    pub fn items_for(&self, consent: Consent) -> impl Iterator<Item = &RemovalItem> {
        self.items
            .iter()
            .filter(move |i| i.ownership.allows(consent))
    }
}

// ---------- App discovery ----------

pub fn list_applications() -> Result<Vec<AppEntry>> {
    use rayon::prelude::*;
    let paths = app_paths()?;
    let last_used = read_last_used_days_batch(&paths);
    let build = |index: usize| {
        let path = &paths[index];
        AppEntry {
            name: app_name(path),
            path: path.clone(),
            bundle_id: read_bundle_id(path),
            size: dir_size(path),
            last_used_days: last_used[index],
        }
    };
    let entries = match rayon::ThreadPoolBuilder::new()
        .num_threads(4)
        .thread_name(|i| format!("tiny-apps-size-{i}"))
        .build()
    {
        Ok(pool) => pool.install(|| (0..paths.len()).into_par_iter().map(build).collect()),
        Err(_) => (0..paths.len()).map(build).collect(),
    };
    Ok(entries)
}

/// Like `list_applications`, but reads only each app's bundle identifier, for
/// the duplicate-bundle-id check (O5). Size and last use are left empty.
pub fn list_app_identities() -> Result<Vec<AppEntry>> {
    Ok(app_paths()?.into_iter().map(identity).collect())
}

/// The entry with only the app's name and identifier read.
fn identity(path: PathBuf) -> AppEntry {
    AppEntry {
        name: app_name(&path),
        bundle_id: read_bundle_id(&path),
        path,
        size: 0,
        last_used_days: None,
    }
}

/// The apps that come with macOS, with only their names and identifiers: they
/// can claim a folder's name (`name_claimant`), though none is ever listed for
/// removal. A folder that cannot be read has no apps.
pub fn list_system_app_identities() -> Vec<AppEntry> {
    SYSTEM_APP_DIRS
        .into_iter()
        .flat_map(|dir| app_paths_in(Path::new(dir)).unwrap_or_default())
        .map(identity)
        .collect()
}

/// The CPU architectures an app's executable is built for, the way Finder's
/// "Kind" names them.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppArch {
    AppleSilicon,
    Universal,
    Intel,
    /// No readable Mach-O executable, or one for neither arm64 nor x86_64.
    Other,
}

/// The slow facts of one listed app: its size and when it was last used. A
/// listing that shows names first reads them one app at a time.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AppDetails {
    pub size: u64,
    /// Seconds since 1970 (Spotlight's `kMDItemLastUsedDate`); `None` when
    /// Spotlight has no date.
    pub last_used_unix: Option<i64>,
}

/// Reads one app's `AppDetails`. Read-only; a fact that cannot be read is
/// zero, `None` or `Other`.
pub fn read_app_details(app_path: &Path) -> AppDetails {
    AppDetails {
        size: dir_size(app_path),
        last_used_unix: read_last_used_unix(app_path),
    }
}

/// The architectures the app's executable (`CFBundleExecutable` in
/// `Contents/MacOS`) is built for, from its Mach-O header. Read-only and
/// fast: one Info.plist key and the first 512 bytes. `Other` when unreadable.
pub fn read_app_arch(app_path: &Path) -> AppArch {
    let Some(name) = read_bundle_executable(app_path) else {
        return AppArch::Other;
    };
    // The name comes from the bundle's Info.plist: keep only its last part.
    let Some(file) = Path::new(&name).file_name() else {
        return AppArch::Other;
    };
    let exe = app_path.join("Contents/MacOS").join(file);
    match fs::symlink_metadata(&exe) {
        Ok(meta) if meta.file_type().is_file() => {}
        _ => return AppArch::Other,
    }
    let mut head = [0u8; 512];
    let read = fs::File::open(&exe)
        .and_then(|mut f| std::io::Read::read(&mut f, &mut head))
        .unwrap_or(0);
    mach_o_arch(&head[..read])
}

const CPU_TYPE_X86_64: u32 = 0x0100_0007;
const CPU_TYPE_ARM64: u32 = 0x0100_000C;

/// The architecture of a Mach-O file from its first bytes: a thin binary in
/// either byte order, or a fat (universal) one with up to 16 slices.
fn mach_o_arch(head: &[u8]) -> AppArch {
    let word = |at: usize, big: bool| -> Option<u32> {
        let b: [u8; 4] = head.get(at..at + 4)?.try_into().ok()?;
        Some(if big {
            u32::from_be_bytes(b)
        } else {
            u32::from_le_bytes(b)
        })
    };
    let Some(magic) = word(0, true) else {
        return AppArch::Other;
    };
    let mut cpus = Vec::new();
    match magic {
        0xCAFE_BABE | 0xCAFE_BABF => {
            let entry = if magic == 0xCAFE_BABE { 20 } else { 32 };
            let count = word(4, true).unwrap_or(0) as usize;
            // Java class files share 0xCAFEBABE; their version field is large.
            if count == 0 || count > 16 {
                return AppArch::Other;
            }
            cpus.extend((0..count).filter_map(|i| word(8 + i * entry, true)));
        }
        0xFEED_FACE | 0xFEED_FACF => cpus.extend(word(4, true)),
        0xCEFA_EDFE | 0xCFFA_EDFE => cpus.extend(word(4, false)),
        _ => {}
    }
    match (
        cpus.contains(&CPU_TYPE_ARM64),
        cpus.contains(&CPU_TYPE_X86_64),
    ) {
        (true, true) => AppArch::Universal,
        (true, false) => AppArch::AppleSilicon,
        (false, true) => AppArch::Intel,
        (false, false) => AppArch::Other,
    }
}

fn app_paths() -> Result<Vec<PathBuf>> {
    app_paths_in(Path::new(APPLICATIONS_DIR))
}

fn app_paths_in(dir: &Path) -> Result<Vec<PathBuf>> {
    let entries = fs::read_dir(dir).with_context(|| format!("failed to read {}", dir.display()))?;
    Ok(entries
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| path.extension().is_some_and(|e| e == "app"))
        .collect())
}

fn app_name(path: &Path) -> String {
    path.file_stem()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.display().to_string())
}

fn load_app_entry(path: &Path) -> AppEntry {
    AppEntry {
        name: app_name(path),
        path: path.to_path_buf(),
        bundle_id: read_bundle_id(path),
        size: dir_size(path),
        last_used_days: read_last_used_days(path),
    }
}

pub fn resolve_app_by_name(name: &str) -> Result<AppEntry> {
    let direct = PathBuf::from(APPLICATIONS_DIR).join(format!("{}.app", name));
    if crate::clean::fs_safe::is_dir_safe(&direct) {
        return Ok(load_app_entry(&direct));
    }
    // Case-insensitive fallback
    let entries = fs::read_dir(APPLICATIONS_DIR)
        .with_context(|| format!("failed to read {}", APPLICATIONS_DIR))?;
    for entry in entries.flatten() {
        let p = entry.path();
        if p.extension().map(|e| e == "app").unwrap_or(false) {
            if let Some(stem) = p.file_stem().and_then(|s| s.to_str()) {
                if stem.eq_ignore_ascii_case(name) {
                    return Ok(load_app_entry(&p));
                }
            }
        }
    }
    Err(engine_error!(
        "no app named '{}' found in {}",
        name,
        APPLICATIONS_DIR
    ))
}

fn read_bundle_id(app_path: &Path) -> Option<String> {
    read_info_key(app_path, "CFBundleIdentifier")
}

/// The process name of a running copy of the app (`CFBundleExecutable`), the
/// name `pgrep -x` matches. `None` when it cannot be read.
pub fn read_bundle_executable(app_path: &Path) -> Option<String> {
    read_info_key(app_path, "CFBundleExecutable")
}

fn read_info_key(app_path: &Path, key: &str) -> Option<String> {
    let plist_path = app_path.join("Contents/Info.plist");
    if let Some(value) = crate::plist::read_string(&plist_path, key) {
        return Some(value);
    }
    // On macOS, if the Info.plist file exists as a regular file and Foundation
    // found no string value for `key`, avoid spawning `defaults` redundantly.
    #[cfg(target_os = "macos")]
    if fs::symlink_metadata(&plist_path).is_ok_and(|m| m.file_type().is_file()) {
        return None;
    }
    let info = app_path.join("Contents/Info");
    let output = Command::new("defaults")
        .args(["read", info.to_str()?, key])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let s = String::from_utf8(output.stdout).ok()?.trim().to_string();
    if s.is_empty() {
        None
    } else {
        Some(s)
    }
}

/// Batches `mdls -name kMDItemLastUsedDate -raw` across chunks of 256 app paths
/// instead of spawning one `mdls` subprocess per application.
fn read_last_used_days_batch(paths: &[PathBuf]) -> Vec<Option<u64>> {
    let mut results = vec![None; paths.len()];
    for (chunk_idx, chunk) in paths.chunks(256).enumerate() {
        let base = chunk_idx * 256;
        let mut valid_indices = Vec::with_capacity(chunk.len());
        let mut args: Vec<&str> = Vec::with_capacity(chunk.len() + 3);
        args.extend_from_slice(&["-name", "kMDItemLastUsedDate", "-raw"]);
        for (offset, path) in chunk.iter().enumerate() {
            if let Some(s) = path.to_str() {
                valid_indices.push(base + offset);
                args.push(s);
            }
        }
        if valid_indices.is_empty() {
            continue;
        }
        let Ok(output) = Command::new("/usr/bin/mdls").args(&args).output() else {
            continue;
        };
        if !output.status.success() {
            continue;
        }
        let Ok(stdout) = String::from_utf8(output.stdout) else {
            continue;
        };
        // `mdls -raw` separates values with NUL bytes when given multiple paths.
        let values: Vec<&str> = stdout.split('\0').collect();
        if values.len() == valid_indices.len() {
            for (idx, raw) in valid_indices.into_iter().zip(values) {
                results[idx] = parse_mdls_days_ago(raw.trim());
            }
        } else {
            for idx in valid_indices {
                results[idx] = read_last_used_days(&paths[idx]);
            }
        }
    }
    results
}

fn read_last_used_days(app_path: &Path) -> Option<u64> {
    // mdls -name kMDItemLastUsedDate -raw <path>
    let output = Command::new("mdls")
        .args(["-name", "kMDItemLastUsedDate", "-raw", app_path.to_str()?])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let raw = String::from_utf8(output.stdout).ok()?.trim().to_string();
    parse_mdls_days_ago(&raw)
}

fn read_last_used_unix(app_path: &Path) -> Option<i64> {
    let output = Command::new("mdls")
        .args(["-name", "kMDItemLastUsedDate", "-raw", app_path.to_str()?])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    parse_mdls_unix(String::from_utf8(output.stdout).ok()?.trim())
}

/// `2026-04-15 09:12:33 +0000` as seconds since 1970.
fn parse_mdls_unix(raw: &str) -> Option<i64> {
    let mut words = raw.split_whitespace();
    let (date, time, zone) = (
        words.next()?,
        words.next()?,
        words.next().unwrap_or("+0000"),
    );
    let mut d = date.split('-').map(str::parse::<i64>);
    let day = days_from_civil(d.next()?.ok()?, d.next()?.ok()?, d.next()?.ok()?)?;
    let mut t = time.split(':').map(str::parse::<i64>);
    let (h, m, sec) = (t.next()?.ok()?, t.next()?.ok()?, t.next()?.ok()?);
    if !(0..24).contains(&h) || !(0..60).contains(&m) || !(0..61).contains(&sec) {
        return None;
    }
    let sign = match zone.as_bytes().first()? {
        b'+' => 1,
        b'-' => -1,
        _ => return None,
    };
    let digits = zone.get(1..5)?;
    let offset =
        digits.get(0..2)?.parse::<i64>().ok()? * 3600 + digits.get(2..4)?.parse::<i64>().ok()? * 60;
    Some(day * 86_400 + h * 3600 + m * 60 + sec - sign * offset)
}

fn parse_mdls_days_ago(raw: &str) -> Option<u64> {
    if raw.is_empty() || raw == "(null)" {
        return None;
    }
    // Format: "2026-04-15 09:12:33 +0000"
    let date_part = raw.split_whitespace().next()?;
    let mut parts = date_part.split('-');
    let year: i64 = parts.next()?.parse().ok()?;
    let month: i64 = parts.next()?.parse().ok()?;
    let day: i64 = parts.next()?.parse().ok()?;
    // Days since civil epoch 1970-01-01 using Howard Hinnant's algorithm.
    let last_epoch_day = days_from_civil(year, month, day)?;
    let now_secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_secs() as i64;
    let now_epoch_day = now_secs / 86_400;
    let diff = now_epoch_day - last_epoch_day;
    if diff < 0 {
        Some(0)
    } else {
        Some(diff as u64)
    }
}

fn days_from_civil(y: i64, m: i64, d: i64) -> Option<i64> {
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some(era * 146_097 + doe - 719_468)
}

fn dir_size(path: &Path) -> u64 {
    crate::clean::fs_safe::dir_size_safe(path)
}

// ---------- Sorting & picker ----------

pub fn sort_apps(mut apps: Vec<AppEntry>, sort: &SortBy) -> Vec<AppEntry> {
    match sort {
        SortBy::Size => apps.sort_by_key(|a| std::cmp::Reverse(a.size)),
        SortBy::Name => apps.sort_by_key(|a| a.name.to_lowercase()),
        SortBy::LastUsed => apps.sort_by(|a, b| {
            // Larger "days ago" = less recently used = surface first.
            // None (never tracked) ranks last.
            let ka = a.last_used_days.unwrap_or(0);
            let kb = b.last_used_days.unwrap_or(0);
            match (a.last_used_days.is_none(), b.last_used_days.is_none()) {
                (true, false) => std::cmp::Ordering::Greater,
                (false, true) => std::cmp::Ordering::Less,
                _ => kb.cmp(&ka),
            }
        }),
    }
    apps
}

// ---------- Planning ----------

/// The other folders macOS keeps apps in: Finder and Archive Utility, Keychain
/// Access, and Safari. One that a macOS version lacks adds nothing. Apps inside
/// other apps are not looked for.
const OTHER_SYSTEM_APP_DIRS: [&str; 3] = [
    "/System/Library/CoreServices",
    "/System/Library/CoreServices/Applications",
    "/System/Cryptexes/App/System/Applications",
];

/// The identifiers of the apps that come with macOS, in lower case. `None`
/// when a folder of them could not be read. A full read is kept: the system
/// volume does not change while the program runs.
fn system_app_ids() -> Option<&'static HashSet<String>> {
    static IDS: OnceLock<HashSet<String>> = OnceLock::new();
    if let Some(ids) = IDS.get() {
        return Some(ids);
    }
    let ids = read_system_app_ids()?;
    Some(IDS.get_or_init(|| ids))
}

fn read_system_app_ids() -> Option<HashSet<String>> {
    let mut paths = Vec::new();
    for dir in SYSTEM_APP_DIRS {
        paths.extend(app_paths_in(Path::new(dir)).ok()?);
    }
    for dir in OTHER_SYSTEM_APP_DIRS {
        match fs::symlink_metadata(dir) {
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            _ => paths.extend(app_paths_in(Path::new(dir)).ok()?),
        }
    }
    let ids = paths.iter().filter_map(|path| read_bundle_id(path));
    Some(ids.map(|id| id.to_ascii_lowercase()).collect())
}

/// Whether the Apple app `id` at `path` belongs to macOS, not to the person:
/// it (or the link to it, as `Safari.app` in `/Applications` is) carries a
/// system flag, it lives in the system's own tree, or it is a copy of an app in
/// `system`, whose settings and caches the copy shares. Apple's apps from the
/// App Store (Xcode, Pages) are none of these and go like any other app. What
/// cannot be read counts as macOS's, so doubt never removes one.
fn is_part_of_macos(id: &str, path: &Path, system: Option<&HashSet<String>>) -> bool {
    let Ok(meta) = fs::symlink_metadata(path) else {
        return true;
    };
    if crate::clean::failure_cause::has_system_flag(&meta) {
        return true;
    }
    if system.is_none_or(|ids| ids.contains(&id.to_ascii_lowercase())) {
        return true;
    }
    fs::canonicalize(path).map_or(true, |real| {
        real.starts_with("/System") && !real.starts_with("/System/Volumes/Data")
    })
}

/// Why an app may not be removed at all, if it may not: an app that is part of
/// macOS, or a Homebrew cask unless `force`.
pub fn blocked_reason(app: &AppEntry, force: bool) -> Option<String> {
    match &app.bundle_id {
        Some(bid)
            if bid.starts_with(SYSTEM_BUNDLE_PREFIX)
                && is_part_of_macos(bid, &app.path, system_app_ids()) =>
        {
            return Some(format!("system app ({}) — refuse", bid));
        }
        None if is_known_system_app_name(&app.name) => {
            return Some(format!(
                "looks like a system app ({}) and CFBundleIdentifier could not be read — refuse",
                app.name
            ));
        }
        _ => {}
    }
    (is_brew_cask(&app.name) && !force).then(|| {
        format!(
            "looks like a Homebrew cask — use `brew uninstall --cask {}` (or pass --force)",
            app.name.to_lowercase()
        )
    })
}

/// `inventory` is the installed-app list used to spot another copy of the same
/// bundle id (O5); `None` means it could not be read.
pub fn build_plan(
    app: &AppEntry,
    opts: &UninstallOpts,
    inventory: Option<&[AppEntry]>,
) -> Result<Plan> {
    build_plan_in(
        app,
        opts,
        inventory,
        crate::clean::trash_plan::account_home().as_deref(),
    )
}

/// `build_plan` with the home folder the leftovers are looked up under. No
/// home means no leftovers.
pub fn build_plan_in(
    app: &AppEntry,
    opts: &UninstallOpts,
    inventory: Option<&[AppEntry]>,
    home: Option<&Path>,
) -> Result<Plan> {
    let mut items: Vec<RemovalItem> = Vec::new();
    if !opts.leftovers_only {
        items.push(RemovalItem {
            path: app.path.clone(),
            size: app.size,
            kind: ItemKind::AppBundle,
            ownership: Ownership::AppBundle,
        });
    }

    if let (false, Some(home)) = (opts.shallow, home) {
        items.extend(ownership::find_leftovers(
            home,
            app.bundle_id.as_deref(),
            inventory,
            &app.path,
            opts.by_name,
        ));
    }

    Ok(Plan {
        app: app.clone(),
        items,
        blocked: blocked_reason(app, opts.force),
    })
}

fn is_brew_cask(name: &str) -> bool {
    is_cask_in(Path::new("/opt/homebrew"), Path::new("/usr/local"), name)
}

/// Whether Homebrew's prefix for Apple silicon, or the one for Intel, records the cask. The Intel prefix counts only with its `brew`:
/// records left there by a move from an Intel Mac have no Homebrew to remove the app with.
fn is_cask_in(silicon: &Path, intel: &Path, name: &str) -> bool {
    let cask = Path::new("Caskroom").join(name.to_lowercase().replace(' ', "-"));
    silicon.join(&cask).is_dir() || (intel.join(&cask).is_dir() && intel.join("bin/brew").exists())
}

// ---------- Execution ----------

/// Freezes the app identity and every candidate before the CLI's consent prompt.
pub fn prepare_plan(plan: &Plan) -> Result<CheckedPlan> {
    let home = crate::clean::trash_plan::account_home()
        .ok_or_else(|| engine_error!("home folder unknown"))?;
    build_checked_plan(
        plan,
        &home,
        Path::new(APPLICATIONS_DIR),
        read_bundle_executable(&plan.app.path),
    )
    .map_err(|error| engine_error!("{error}"))
}

/// Runs only the selected consent class under the saved-protection lease.
pub fn execute_prepared_plan(plan: &CheckedPlan, hard: bool, consent: Consent) -> Result<()> {
    use crate::clean::finder_trash::FinderTrash;
    use crate::clean::fs_safe::SafeDelete;
    use crate::clean::open_files::ProcessOpenFiles;
    use crate::clean::process::RunnerProbe;
    use crate::clean::protection_store::ProtectionStore;
    use crate::runner::RealRunner;
    let home = crate::clean::trash_plan::account_home()
        .ok_or_else(|| engine_error!("home folder unknown"))?;
    let store = ProtectionStore::for_account()
        .map_err(|error| engine_error!("cannot read kept paths: {error}"))?;
    let lease = store
        .lease()
        .map_err(|error| engine_error!("cannot lock kept paths: {error}"))?;
    let ctx = UninstallContext {
        home: &home,
        probe: &RunnerProbe(&RealRunner),
        trash: &FinderTrash,
        open_files: &ProcessOpenFiles::new(),
        cancel: None,
        progress: None,
        policy: &lease,
    };
    let report = execute_prepared_with(
        plan,
        consent,
        &ctx,
        hard.then_some(&SafeDelete as &dyn crate::clean::fs_safe::Delete),
    )?;
    let failures: Vec<_> = report
        .results
        .iter()
        .filter(|item| {
            !matches!(
                item.outcome,
                crate::clean::checked_execute::ItemOutcome::MovedToTrash
                    | crate::clean::checked_execute::ItemOutcome::Deleted
            )
        })
        .map(|item| format!("{}: {:?}", item.path.display(), item.outcome))
        .collect();
    if failures.is_empty() && report.stopped.is_none() {
        Ok(())
    } else {
        Err(engine_error!(
            "uninstall incomplete: {}; stopped: {:?}",
            failures.join("; "),
            report.stopped
        ))
    }
}

// The production wrapper and fixture checks share consent selection and the
// checked executor; tests replace only the execution environment and sinks.
fn execute_prepared_with(
    plan: &CheckedPlan,
    consent: Consent,
    ctx: &UninstallContext<'_>,
    delete: Option<&dyn crate::clean::fs_safe::Delete>,
) -> Result<UninstallReport> {
    let selection = plan
        .items()
        .iter()
        .enumerate()
        .filter(|(_, item)| item.ownership().allows(consent))
        .map(|(index, _)| index)
        .collect();
    checked::execute_cli_uninstall(plan, &selection, ctx, delete)
        .map_err(|error| engine_error!("{error}"))
}

pub fn execute_plan(plan: &Plan, hard: bool, consent: Consent) -> Result<()> {
    execute_prepared_plan(&prepare_plan(plan)?, hard, consent)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_apps_that_come_with_macos_are_read_with_their_identifiers() {
        let apps = list_system_app_identities();
        for (name, id) in [
            ("Notes", "com.apple.Notes"),
            ("Terminal", "com.apple.Terminal"),
        ] {
            let app = apps.iter().find(|app| app.name == name).unwrap();
            assert_eq!(app.bundle_id.as_deref(), Some(id));
        }
    }

    #[test]
    fn a_cask_is_found_in_either_homebrew_prefix() {
        let (silicon, intel) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let found = |name| is_cask_in(silicon.path(), intel.path(), name);
        fs::create_dir_all(silicon.path().join("Caskroom/zed")).unwrap();
        fs::create_dir_all(intel.path().join("Caskroom/visual-studio-code")).unwrap();
        assert!(found("Zed"));
        assert!(!found("Visual Studio Code"), "no brew in that prefix");
        fs::create_dir(intel.path().join("bin")).unwrap();
        fs::write(intel.path().join("bin/brew"), "").unwrap();
        assert!(found("Visual Studio Code"));
        assert!(!found("Notes"));
    }

    #[test]
    fn parse_mdls_unix_reads_date_time_and_zone() {
        assert_eq!(parse_mdls_unix("1970-01-02 00:00:00 +0000"), Some(86_400));
        assert_eq!(
            parse_mdls_unix("2026-12-02 16:28:05 +0000"),
            Some(1_796_228_885)
        );
        assert_eq!(parse_mdls_unix("1970-01-01 07:00:00 +0700"), Some(0));
        assert_eq!(parse_mdls_unix("(null)"), None);
        assert_eq!(parse_mdls_unix(""), None);
    }

    fn fat(cpus: &[u32]) -> Vec<u8> {
        let mut head = vec![0xCA, 0xFE, 0xBA, 0xBE];
        head.extend((cpus.len() as u32).to_be_bytes());
        for cpu in cpus {
            head.extend(cpu.to_be_bytes());
            head.extend([0u8; 16]);
        }
        head
    }

    #[test]
    fn mach_o_arch_names_thin_fat_and_foreign_files() {
        let thin_arm = [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01];
        let thin_intel = [0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01];
        assert_eq!(mach_o_arch(&thin_arm), AppArch::AppleSilicon);
        assert_eq!(mach_o_arch(&thin_intel), AppArch::Intel);
        assert_eq!(
            mach_o_arch(&fat(&[CPU_TYPE_X86_64, CPU_TYPE_ARM64])),
            AppArch::Universal
        );
        assert_eq!(mach_o_arch(&fat(&[CPU_TYPE_ARM64])), AppArch::AppleSilicon);
        // A Java class file: same magic, a version where the slice count sits.
        assert_eq!(
            mach_o_arch(&[0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52]),
            AppArch::Other
        );
        assert_eq!(mach_o_arch(b"#!/bin/sh\n"), AppArch::Other);
        assert_eq!(mach_o_arch(&[]), AppArch::Other);
    }

    #[test]
    fn read_app_arch_reads_the_bundle_executable() {
        let dir = tempfile::tempdir().unwrap();
        let app = dir.path().join("Fixture.app");
        fs::create_dir_all(app.join("Contents/MacOS")).unwrap();
        fs::write(
            app.join("Contents/Info.plist"),
            r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Fixture</string></dict></plist>"#,
        )
        .unwrap();
        assert_eq!(read_app_arch(&app), AppArch::Other, "no executable yet");
        fs::write(
            app.join("Contents/MacOS/Fixture"),
            fat(&[CPU_TYPE_X86_64, CPU_TYPE_ARM64]),
        )
        .unwrap();
        assert_eq!(read_app_arch(&app), AppArch::Universal);
        fs::write(
            app.join("Contents/MacOS/Fixture"),
            [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01],
        )
        .unwrap();
        assert_eq!(read_app_arch(&app), AppArch::AppleSilicon);
        assert!(
            read_app_details(&app).size > 0,
            "the bundle's files are counted"
        );
    }

    #[test]
    fn parse_mdls_handles_null_and_empty() {
        assert_eq!(parse_mdls_days_ago(""), None);
        assert_eq!(parse_mdls_days_ago("(null)"), None);
    }

    #[test]
    fn parse_mdls_extracts_days() {
        // 1970-01-01 → epoch day 0; today is many days later, must be >= 20000.
        let days = parse_mdls_days_ago("1970-01-01 00:00:00 +0000").unwrap();
        assert!(days >= 20_000);
    }

    #[test]
    fn sort_size_desc() {
        let apps = vec![mk("A", 100), mk("B", 300), mk("C", 200)];
        let s = sort_apps(apps, &SortBy::Size);
        assert_eq!(s[0].name, "B");
        assert_eq!(s[2].name, "A");
    }

    fn item(name: &str, ownership: Ownership) -> RemovalItem {
        RemovalItem {
            path: PathBuf::from(name),
            size: 10,
            kind: ItemKind::Leftover,
            ownership,
        }
    }

    #[test]
    fn items_for_filters_by_consent_and_total_excludes_unremovable() {
        let plan = Plan {
            app: mk("A", 0),
            blocked: None,
            items: vec![
                item(
                    "cache",
                    Ownership::Owned {
                        class: LeftoverClass::Regenerable,
                    },
                ),
                item(
                    "data",
                    Ownership::Owned {
                        class: LeftoverClass::DataRisk,
                    },
                ),
                item("shared", Ownership::ReportOnly { reason: "r".into() }),
                item("odd", Ownership::Uncertain { reason: "r".into() }),
            ],
        };
        let paths = |c| {
            plan.items_for(c)
                .map(|i| i.path.to_str().unwrap().to_string())
                .collect::<Vec<_>>()
        };
        assert_eq!(paths(Consent::Unattended), ["cache"]);
        assert_eq!(paths(Consent::Explicit), ["cache", "data"]);
        assert_eq!(plan.total_size(), 20);
    }

    #[test]
    fn blocked_reason_refuses_system_apps_only() {
        let mut app = mk("Zzz Fixture Tool", 0);
        assert_eq!(blocked_reason(&app, false), None);
        // Nothing at its path: an Apple app that cannot be read is refused.
        app.bundle_id = Some("com.apple.fixture".into());
        assert!(blocked_reason(&app, false).unwrap().contains("system app"));
        assert!(blocked_reason(&app, true).unwrap().contains("system app"));
    }

    #[test]
    fn an_apple_app_the_person_installed_is_not_part_of_macos() {
        let dir = tempfile::tempdir().unwrap();
        let app = dir.path().join("Zzz Fixture Xcode.app");
        fs::create_dir(&app).unwrap();
        let system = HashSet::from(["com.apple.terminal".to_string()]);
        let part = |id, system| is_part_of_macos(id, &app, system);
        assert!(!part("com.apple.dt.Xcode", Some(&system)));
        // A copy of a macOS app shares its settings, whatever it is called.
        assert!(part("com.apple.Terminal", Some(&system)));
        assert!(part("com.apple.dt.Xcode", None), "the system's apps unread");
    }

    /// `/Applications/Safari.app` is a link into the system.
    #[test]
    fn a_link_into_the_system_is_part_of_macos() {
        let dir = tempfile::tempdir().unwrap();
        let link = dir.path().join("Zzz Fixture.app");
        // Exists on every Mac, and holds no app identifier of its own.
        std::os::unix::fs::symlink("/System/Library", &link).unwrap();
        assert!(is_part_of_macos(
            "com.apple.fixture",
            &link,
            Some(&HashSet::new())
        ));
    }

    /// On a real Mac: the ids are read, a copy of Terminal is refused and Xcode's is not.
    #[cfg(target_os = "macos")]
    #[test]
    fn the_apps_of_this_macos_are_known() {
        let ids = system_app_ids().unwrap();
        for id in ["com.apple.terminal", "com.apple.finder", "com.apple.notes"] {
            assert!(ids.contains(id), "{id}");
        }
        assert!(!ids.contains("com.apple.dt.xcode"));
        let dir = tempfile::tempdir().unwrap();
        let mut app = mk("Zzz Fixture Xcode", 0);
        app.path = dir.path().join("Zzz Fixture Xcode.app");
        fs::create_dir(&app.path).unwrap();
        app.bundle_id = Some("com.apple.dt.Xcode".into());
        assert_eq!(blocked_reason(&app, false), None);
        app.bundle_id = Some("com.apple.Terminal".into());
        assert!(blocked_reason(&app, true).unwrap().contains("system app"));
    }

    #[test]
    fn build_plan_in_looks_under_the_given_home_only() {
        let home = tempfile::tempdir().unwrap();
        let cache = home.path().join("Library/Caches/com.example.Fixture");
        fs::create_dir_all(&cache).unwrap();
        let mut app = mk("Zzz Fixture Tool", 0);
        app.bundle_id = Some("com.example.Fixture".into());
        let opts = UninstallOpts {
            shallow: false,
            leftovers_only: true,
            force: false,
            by_name: crate::options::NameSearch::Off,
        };
        let plan = build_plan_in(&app, &opts, Some(&[]), Some(home.path())).unwrap();
        assert_eq!(plan.items.len(), 1);
        assert_eq!(plan.items[0].path, cache);
        let none = build_plan_in(&app, &opts, Some(&[]), None).unwrap();
        assert!(none.items.is_empty());
    }

    fn mk(name: &str, size: u64) -> AppEntry {
        AppEntry {
            name: name.to_string(),
            path: PathBuf::from(format!("/Applications/{}.app", name)),
            bundle_id: None,
            size,
            last_used_days: None,
        }
    }
}
