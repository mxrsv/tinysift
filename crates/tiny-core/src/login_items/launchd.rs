//! What launchd says, read and changed through `/bin/launchctl` by way of
//! the runner (never a shell string). Exit codes are ambiguous (`bootstrap`
//! of a disabled and of an already-loaded label both exit 5, `bootout` of a
//! label that is not loaded exits 3, `print` of an unknown one 113), so a
//! caller judges a change only by reading the state again afterwards.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

use crate::runner::CommandRunner;

pub(crate) const LAUNCHCTL: &str = "/bin/launchctl";
const TIMEOUT: Duration = Duration::from_secs(10);

/// A `launchctl disable`/`enable` override for one label.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Override {
    Enabled,
    Disabled,
}

/// One service in a domain's `services` table.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Service {
    /// `None` when it is loaded but not running.
    pub pid: Option<u32>,
}

/// One domain's loaded services, by label.
pub type Services = HashMap<String, Service>;

/// The services table of `launchctl print <domain>`: lines
/// `<pid> <last exit> <label>` between `\tservices = {` and its `\t}`.
pub fn parse_services(text: &str) -> Services {
    let mut services = Services::new();
    let mut inside = false;
    for line in text.lines() {
        if !inside {
            inside = line == "\tservices = {";
            continue;
        }
        if line == "\t}" {
            break;
        }
        let trimmed = line.trim_start();
        let Some((pid_str, rest)) = trimmed.split_once(char::is_whitespace) else {
            continue;
        };
        let rest = rest.trim_start();
        let Some((_status, label)) = rest.split_once(char::is_whitespace) else {
            continue;
        };
        let label = label.trim();
        if label.is_empty() {
            continue;
        }
        let pid = pid_str.parse::<u32>().ok().filter(|pid| *pid > 0);
        services.insert(label.to_string(), Service { pid });
    }
    services
}

/// The overrides of `launchctl print-disabled <domain>`: lines
/// `"<label>" => enabled|disabled` (older macOS: `=> false|true`, where
/// `true` means disabled).
pub fn parse_overrides(text: &str) -> HashMap<String, Override> {
    text.lines()
        .filter_map(|line| {
            let (label, value) = line.trim().split_once(" => ")?;
            let label = label.trim().strip_prefix('"')?.strip_suffix('"')?;
            let value = match value.trim() {
                "disabled" | "true" => Override::Disabled,
                "enabled" | "false" => Override::Enabled,
                _ => return None,
            };
            Some((label.to_string(), value))
        })
        .collect()
}

/// How a job's file is told in `launchctl print`.
const JOB_PATH: &str = "\tpath = ";

/// The `path = …` line of `launchctl print <domain>/<label>`; a job with no
/// file has none, or one in brackets (`(submitted by …)`).
pub fn parse_job_file(text: &str) -> Option<PathBuf> {
    text.lines()
        .find_map(|line| line.strip_prefix(JOB_PATH))
        .filter(|path| path.starts_with('/'))
        .map(PathBuf::from)
}

/// `launchctl` for one user id.
pub struct Launchctl<'a> {
    pub runner: &'a dyn CommandRunner,
    pub uid: u32,
}

/// A failed `launchctl` call: its exit code and what it printed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CallFailure(pub String);

impl Launchctl<'_> {
    fn gui(&self) -> String {
        format!("gui/{}", self.uid)
    }

    fn call(&self, args: &[&str]) -> Result<String, CallFailure> {
        match self.runner.output(LAUNCHCTL, args, TIMEOUT) {
            Ok(outcome) if outcome.success() => Ok(outcome.stdout),
            Ok(outcome) => {
                let said = outcome.stderr.trim();
                let said = if said.is_empty() {
                    outcome.stdout.trim()
                } else {
                    said
                };
                let code = outcome
                    .status
                    .map_or_else(|| "a signal".to_string(), |code| format!("exit {code}"));
                Err(CallFailure(format!(
                    "launchctl {} failed ({code}){}",
                    args.first().copied().unwrap_or_default(),
                    if said.is_empty() {
                        String::new()
                    } else {
                        format!(": {said}")
                    }
                )))
            }
            Err(error) => Err(CallFailure(error.to_string())),
        }
    }

    /// The user's loaded services (`print gui/<uid>`).
    pub fn gui_services(&self) -> Result<Services, CallFailure> {
        self.call(&["print", &self.gui()])
            .map(|text| parse_services(&text))
    }

    /// The system domain's loaded services (`print system`), readable by
    /// anyone.
    pub fn system_services(&self) -> Result<Services, CallFailure> {
        self.call(&["print", "system"])
            .map(|text| parse_services(&text))
    }

    /// The user's overrides (`print-disabled gui/<uid>`), both values.
    pub fn gui_overrides(&self) -> Result<HashMap<String, Override>, CallFailure> {
        self.call(&["print-disabled", &self.gui()])
            .map(|text| parse_overrides(&text))
    }

    /// The system domain's overrides (`print-disabled system`), readable without root.
    pub fn system_overrides(&self) -> Result<HashMap<String, Override>, CallFailure> {
        self.call(&["print-disabled", "system"])
            .map(|text| parse_overrides(&text))
    }

    pub fn disable(&self, label: &str) -> Result<(), CallFailure> {
        self.call(&["disable", &format!("{}/{label}", self.gui())])
            .map(drop)
    }

    pub fn enable(&self, label: &str) -> Result<(), CallFailure> {
        self.call(&["enable", &format!("{}/{label}", self.gui())])
            .map(drop)
    }

    pub fn bootout(&self, label: &str) -> Result<(), CallFailure> {
        self.call(&["bootout", &format!("{}/{label}", self.gui())])
            .map(drop)
    }

    pub fn bootstrap(&self, plist: &Path) -> Result<(), CallFailure> {
        let plist = plist.to_string_lossy();
        self.call(&["bootstrap", &self.gui(), &plist]).map(drop)
    }

    /// The file launchd read the job `label` from (`print gui/<uid>/<label>`),
    /// `None` for a job with no file.
    pub fn job_file(&self, label: &str) -> Result<Option<PathBuf>, CallFailure> {
        let text = self.call(&["print", &format!("{}/{label}", self.gui())])?;
        if !text.lines().any(|line| line.starts_with(JOB_PATH)) {
            return Err(CallFailure(format!("launchctl names no path for {label}")));
        }
        Ok(parse_job_file(&text))
    }

    /// One label's state in `gui/<uid>`, read fresh: two calls, a few ms each.
    pub fn label_state(&self, label: &str) -> Result<LabelState, CallFailure> {
        let services = self.gui_services()?;
        let overrides = self.gui_overrides()?;
        Ok(LabelState {
            service: services.get(label).copied(),
            override_value: overrides.get(label).copied(),
        })
    }
}

/// What launchd says about one label in the user's domain.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LabelState {
    /// `None` when it is not loaded.
    pub service: Option<Service>,
    pub override_value: Option<Override>,
}

impl LabelState {
    pub fn loaded(&self) -> bool {
        self.service.is_some()
    }

    pub fn pid(&self) -> Option<u32> {
        self.service.and_then(|s| s.pid)
    }

    pub fn disabled(&self) -> bool {
        self.override_value == Some(Override::Disabled)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Shaped like `launchctl print gui/501` on macOS 27.3 (2026-12-05).
    const PRINT: &str = "gui/501 = {\n\ttype = login\n\tservices = {\n\t\t   45591      - \tapplication.com.apple.Preview.1.2\n\t\t       0      0 \tcom.example.idle\n\t\t    3448   (pe) \tcom.example.running\n\t}\n\n\tunmanaged processes = {\n\t\t1 - x\n\t}\n\tdisabled services = {\n\t\t\"com.example.idle\" => disabled\n\t}\n}\n";

    #[test]
    fn the_services_table_gives_pids_and_loaded_labels() {
        let services = parse_services(PRINT);
        assert_eq!(services.len(), 3);
        assert_eq!(services["com.example.running"].pid, Some(3448));
        assert_eq!(services["com.example.idle"].pid, None);
        assert!(!services.contains_key("x"));
    }

    #[test]
    fn service_labels_with_spaces_are_not_truncated() {
        let text = "gui/501 = {\n\tservices = {\n\t\t    1234      0 \tMy Custom Agent\n\t}\n}\n";
        let services = parse_services(text);
        assert_eq!(services["My Custom Agent"].pid, Some(1234));
    }

    #[test]
    fn a_job_names_the_file_it_was_read_from() {
        let text = "gui/501/a.b = {\n\tactive count = 0\n\tpath = /Users/x/Library/LaunchAgents/a b.plist\n\ttype = LaunchAgent\n\tenvironment = {\n\t\tpath = /bin\n\t}\n}\n";
        assert_eq!(
            parse_job_file(text),
            Some("/Users/x/Library/LaunchAgents/a b.plist".into())
        );
        for none in ["gui/501/a.b = {\n}\n", "\tpath = (submitted by x.1)\n"] {
            assert_eq!(parse_job_file(none), None);
        }
    }

    #[test]
    fn overrides_read_both_values_and_the_old_spelling() {
        let text = "\tdisabled services = {\n\t\t\"a.b\" => enabled\n\t\t\"c.d\" => disabled\n\t\t\"e.f\" => true\n\t\t\"g.h\" => false\n\t}\n";
        let overrides = parse_overrides(text);
        assert_eq!(overrides["a.b"], Override::Enabled);
        assert_eq!(overrides["c.d"], Override::Disabled);
        assert_eq!(overrides["e.f"], Override::Disabled);
        assert_eq!(overrides["g.h"], Override::Enabled);
    }
}
