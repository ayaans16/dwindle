//! Paste guard decisions and the per-app allowlist (PRD F5, F6).
//!
//! The shell sees Cmd+V, asks for a decision with the frontmost app's bundle
//! id, and holds the paste while the warning is up. Nothing here touches the
//! keyboard or the pasteboard.

use std::collections::BTreeSet;

use crate::detector::Pattern;

/// Allowed out of the box: terminals and code editors, where pasting a key is
/// usually intended. The user can remove any of them.
pub const DEFAULT_ALLOWLIST: [&str; 25] = [
    // Terminals
    "com.apple.Terminal",
    "com.googlecode.iterm2",
    "com.mitchellh.ghostty",
    "com.github.wez.wezterm",
    "dev.warp.Warp-Stable",
    "net.kovidgoyal.kitty",
    "org.alacritty",
    // Editors and IDEs
    "com.apple.dt.Xcode",
    "com.microsoft.VSCode",
    "com.microsoft.VSCodeInsiders",
    "com.todesktop.230313mzl4w4u92", // Cursor
    "dev.zed.Zed",
    "com.sublimetext.4",
    "com.google.android.studio",
    "com.jetbrains.intellij",
    "com.jetbrains.intellij.ce",
    "com.jetbrains.pycharm",
    "com.jetbrains.pycharm.ce",
    "com.jetbrains.WebStorm",
    "com.jetbrains.goland",
    "com.jetbrains.rustrover",
    "com.jetbrains.CLion",
    "com.jetbrains.rider",
    "com.jetbrains.PhpStorm",
    "com.jetbrains.datagrip",
];

/// What the shell should do with a Cmd+V.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum PasteDecision {
    /// Let the paste through untouched.
    Pass,
    /// Hold the paste and show the warning panel.
    Warn {
        pattern_name: String,
        pattern_label: String,
    },
}

/// Bundle ids where a flagged secret may be pasted without a warning.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Allowlist {
    bundle_ids: BTreeSet<String>,
}

impl Allowlist {
    pub fn with_defaults() -> Self {
        Self::from_ids(DEFAULT_ALLOWLIST.iter().map(|id| (*id).to_owned()))
    }

    /// Builds a list from stored ids. Blank entries are dropped.
    pub fn from_ids(ids: impl IntoIterator<Item = String>) -> Self {
        Self {
            bundle_ids: ids
                .into_iter()
                .map(|id| id.trim().to_owned())
                .filter(|id| !id.is_empty())
                .collect(),
        }
    }

    /// Bundle ids compare case-insensitively, as macOS treats them.
    pub fn contains(&self, bundle_id: &str) -> bool {
        self.bundle_ids
            .iter()
            .any(|id| id.eq_ignore_ascii_case(bundle_id))
    }

    pub fn add(&mut self, bundle_id: &str) {
        let bundle_id = bundle_id.trim();
        if !bundle_id.is_empty() && !self.contains(bundle_id) {
            self.bundle_ids.insert(bundle_id.to_owned());
        }
    }

    pub fn remove(&mut self, bundle_id: &str) {
        self.bundle_ids
            .retain(|id| !id.eq_ignore_ascii_case(bundle_id));
    }

    /// Sorted ids, for storage and display.
    pub fn ids(&self) -> Vec<String> {
        self.bundle_ids.iter().cloned().collect()
    }
}

/// Decides what to do with a Cmd+V.
///
/// `armed` is the pattern flagged for the copy that is on the clipboard now,
/// if any. An unknown target app is warned about, not trusted.
pub fn decide(
    armed: Option<Pattern>,
    target_bundle_id: Option<&str>,
    allowlist: &Allowlist,
) -> PasteDecision {
    match (armed, target_bundle_id) {
        (None, _) => PasteDecision::Pass,
        (Some(_), Some(target)) if allowlist.contains(target) => PasteDecision::Pass,
        (Some(pattern), _) => PasteDecision::Warn {
            pattern_name: pattern.name().to_owned(),
            pattern_label: pattern.label().to_owned(),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SLACK: &str = "com.tinyspeck.slackmacgap";
    const TERMINAL: &str = "com.apple.Terminal";

    fn warn(pattern: Pattern) -> PasteDecision {
        PasteDecision::Warn {
            pattern_name: pattern.name().to_owned(),
            pattern_label: pattern.label().to_owned(),
        }
    }

    #[test]
    fn nothing_flagged_always_passes() {
        let list = Allowlist::default();
        assert_eq!(decide(None, Some(SLACK), &list), PasteDecision::Pass);
        assert_eq!(decide(None, None, &list), PasteDecision::Pass);
    }

    #[test]
    fn flagged_into_unlisted_app_warns() {
        let list = Allowlist::with_defaults();
        assert_eq!(
            decide(Some(Pattern::GitHubToken), Some(SLACK), &list),
            warn(Pattern::GitHubToken)
        );
    }

    #[test]
    fn flagged_into_allowlisted_app_passes() {
        let list = Allowlist::with_defaults();
        assert_eq!(
            decide(Some(Pattern::PemPrivateKey), Some(TERMINAL), &list),
            PasteDecision::Pass
        );
    }

    #[test]
    fn unknown_target_warns() {
        let list = Allowlist::with_defaults();
        assert_eq!(decide(Some(Pattern::Jwt), None, &list), warn(Pattern::Jwt));
    }

    #[test]
    fn bundle_ids_match_case_insensitively() {
        let list = Allowlist::with_defaults();
        assert!(list.contains("COM.APPLE.TERMINAL"));
        assert_eq!(
            decide(Some(Pattern::Jwt), Some("com.apple.terminal"), &list),
            PasteDecision::Pass
        );
    }

    #[test]
    fn always_allow_then_remove() {
        let mut list = Allowlist::default();
        list.add(SLACK);
        assert!(list.contains(SLACK));
        list.add(&SLACK.to_uppercase());
        assert_eq!(list.ids().len(), 1, "no case-variant duplicates");
        list.remove(&SLACK.to_uppercase());
        assert!(!list.contains(SLACK));
    }

    #[test]
    fn defaults_cover_terminals_and_editors_without_duplicates() {
        let list = Allowlist::with_defaults();
        assert_eq!(list.ids().len(), DEFAULT_ALLOWLIST.len());
        for id in [
            "com.apple.Terminal",
            "com.googlecode.iterm2",
            "com.microsoft.VSCode",
            "com.apple.dt.Xcode",
        ] {
            assert!(list.contains(id), "{id}");
        }
        assert!(!list.contains(SLACK));
    }

    #[test]
    fn stored_ids_are_trimmed_and_blanks_dropped() {
        let list = Allowlist::from_ids([
            " com.apple.Terminal ".to_owned(),
            String::new(),
            "  ".to_owned(),
        ]);
        assert_eq!(list.ids(), vec!["com.apple.Terminal".to_owned()]);
        let mut list = list;
        list.add("   ");
        assert_eq!(list.ids().len(), 1);
    }
}
