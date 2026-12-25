//! `sift login-items`: the same list as the app's Login Items page,
//! read-only. Turning items off and on is the app's job.

use anyhow::{Context, Result};
use tiny_core::login_items::{
    self, Control, Env, ItemKind, LoginItem, OwnerState, SessionList, SignatureCache, StartKind,
};
use tiny_core::runner::RealRunner;

use crate::cli::LoginItemsOpts;

pub fn run(opts: LoginItemsOpts) -> Result<()> {
    let home =
        tiny_core::clean::trash_plan::account_home().context("could not find your home folder")?;
    let runner = RealRunner;
    let list = SessionList;
    let env = Env::for_home(&home, &runner, &list);
    let report = login_items::list(&env, &SignatureCache::default());
    if opts.json {
        println!("{}", serde_json::to_string_pretty(&report)?);
        return Ok(());
    }
    let (open, background): (Vec<&LoginItem>, Vec<&LoginItem>) = report
        .items
        .iter()
        .partition(|item| item.kind == ItemKind::OpenAtLogin);
    print_section("Open at login", &open);
    println!();
    print_section("In the background", &background);
    let running = report.items.iter().filter(|i| i.pid.is_some()).count();
    println!();
    println!("{} items, {running} running now.", report.items.len());
    if !report.open_at_login_available {
        println!("Note: the Open at Login list could not be read.");
    }
    for warning in &report.warnings {
        eprintln!("warning: {warning}");
    }
    Ok(())
}

fn print_section(title: &str, items: &[&LoginItem]) {
    println!("{title}");
    if items.is_empty() {
        println!("  (none)");
        return;
    }
    println!(
        "  {:<44}  {:<22}  {:<14}  {:<10}  SWITCH",
        "NAME", "OWNER", "NOW", "STARTS"
    );
    for item in items {
        println!(
            "  {:<44}  {:<22}  {:<14}  {:<10}  {}",
            clip(&item.name, 44),
            clip(&owner_cell(item), 22),
            now_cell(item),
            starts_cell(item),
            switch_cell(item)
        );
    }
}

fn clip(text: &str, width: usize) -> String {
    if text.chars().count() <= width {
        return text.to_string();
    }
    let kept: String = text.chars().take(width.saturating_sub(1)).collect();
    format!("{kept}…")
}

fn owner_cell(item: &LoginItem) -> String {
    match item.owner.state {
        OwnerState::Installed => item.owner.name.clone().unwrap_or_default(),
        OwnerState::Gone => match &item.owner.name {
            Some(name) => format!("{name} (gone)"),
            None => "app is gone".into(),
        },
        OwnerState::Unknown => "-".into(),
    }
}

fn now_cell(item: &LoginItem) -> String {
    match item.pid {
        Some(pid) => format!("running {pid}"),
        None => "-".into(),
    }
}

fn starts_cell(item: &LoginItem) -> &'static str {
    if !item.enabled {
        return "off";
    }
    match item.start {
        StartKind::AtLogin => "at login",
        StartKind::AlwaysOn => "always on",
        StartKind::Scheduled => "scheduled",
        StartKind::OnDemand => "on demand",
    }
}

fn switch_cell(item: &LoginItem) -> String {
    let control = match item.control {
        Control::Switchable => "yes",
        Control::Admin => "admin only",
        Control::SystemSettings => "System Settings",
        Control::Unreadable => "can't read",
    };
    if item.not_apple_signed {
        format!("{control}, not signed by Apple")
    } else if !item.signature_checked {
        format!("{control}, not checked")
    } else {
        control.to_string()
    }
}
