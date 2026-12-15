//! Arm and clear policy (PRD F3, F4).
//!
//! A pure state machine. The shell reports each pasteboard change with its
//! change count and calls [`Policy::tick`] on every poll; it passes the time in
//! as monotonic milliseconds, so nothing here reads a clock or the pasteboard.
//!
//! The one rule that matters most: a clear is only ever requested for the
//! change count that was flagged. If anything newer has been copied, the
//! secret is already gone and the newer copy must not be clobbered.

use std::cmp::max;

use crate::detector::{Pattern, detect};

/// PRD default: clear a flagged secret 30 s after it was copied.
pub const DEFAULT_CLEAR_AFTER_MS: u64 = 30_000;

/// How long the "cleared" state is shown before going back to idle.
pub const CLEARED_DISPLAY_MS: u64 = 5_000;

/// What the menu bar shows.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum GuardState {
    /// Nothing flagged on the clipboard.
    Idle,
    /// A secret is on the clipboard and the clear timer is running.
    Armed,
    /// A flagged secret was just cleared.
    Cleared,
}

/// A snapshot for the UI. Holds the pattern, never any clipboard text.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct GuardStatus {
    pub state: GuardState,
    /// Stable id such as `github_token`, when armed or cleared. Safe to log.
    pub pattern_name: Option<String>,
    /// Display name such as "GitHub token", when armed or cleared.
    pub pattern_label: Option<String>,
    /// Milliseconds left before the clear while armed, otherwise 0.
    pub remaining_ms: u64,
    /// Detection and the paste guard are paused. A secret flagged before the
    /// pause still clears on time.
    pub paused: bool,
    /// Milliseconds until the pause ends; `None` when not paused or paused
    /// until the user resumes.
    pub pause_remaining_ms: Option<u64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum State {
    Idle,
    Armed {
        change_count: i64,
        pattern: Pattern,
        clears_at_ms: u64,
    },
    Cleared {
        pattern: Pattern,
        until_ms: u64,
    },
}

#[derive(Debug)]
pub struct Policy {
    clear_after_ms: u64,
    last_seen_change_count: Option<i64>,
    state: State,
    /// `Some(u64::MAX)` while paused until the user resumes.
    paused_until_ms: Option<u64>,
}

impl Policy {
    pub fn new(clear_after_ms: u64) -> Self {
        Self {
            clear_after_ms,
            last_seen_change_count: None,
            state: State::Idle,
            paused_until_ms: None,
        }
    }

    /// Changes the timer for copies flagged from now on. A secret already
    /// armed keeps the deadline it was given.
    pub fn set_clear_after_ms(&mut self, clear_after_ms: u64) {
        self.clear_after_ms = clear_after_ms;
    }

    pub fn clear_after_ms(&self) -> u64 {
        self.clear_after_ms
    }

    /// Stops flagging new copies until `until_ms`, or until [`Policy::resume`]
    /// when `None`. A secret already armed still clears on time.
    pub fn pause(&mut self, until_ms: Option<u64>) {
        self.paused_until_ms = Some(until_ms.unwrap_or(u64::MAX));
    }

    pub fn resume(&mut self) {
        self.paused_until_ms = None;
    }

    pub fn is_paused(&self, now_ms: u64) -> bool {
        self.paused_until_ms.is_some_and(|until| now_ms < until)
    }

    /// Reports a pasteboard change. `text` is the plain-text item, if any; it
    /// is scanned and dropped, never stored. Concealed copies are not scanned.
    /// Reports older than the last change seen are ignored.
    pub fn on_copy(
        &mut self,
        change_count: i64,
        text: Option<&str>,
        concealed: bool,
        now_ms: u64,
    ) -> GuardStatus {
        if self
            .last_seen_change_count
            .is_some_and(|seen| change_count <= seen)
        {
            return self.status(now_ms);
        }
        self.last_seen_change_count = Some(change_count);

        let finding = if concealed || self.is_paused(now_ms) {
            None
        } else {
            text.and_then(detect)
        };
        // Any newer copy replaces the old clipboard, so a pending clear is dropped.
        self.state = match finding {
            Some(finding) => State::Armed {
                change_count,
                pattern: finding.pattern,
                clears_at_ms: now_ms.saturating_add(self.clear_after_ms),
            },
            None => State::Idle,
        };
        self.status(now_ms)
    }

    /// Called on every poll with the pasteboard's current change count.
    /// Returns the change count to clear once the timer has run out.
    pub fn tick(&mut self, current_change_count: i64, now_ms: u64) -> Option<i64> {
        if self.paused_until_ms.is_some() && !self.is_paused(now_ms) {
            self.paused_until_ms = None;
        }
        match self.state {
            State::Armed {
                change_count,
                clears_at_ms,
                ..
            } => {
                if current_change_count != change_count {
                    // Something newer was copied; the shell will report it.
                    self.state = State::Idle;
                    None
                } else if now_ms >= clears_at_ms {
                    Some(change_count)
                } else {
                    None
                }
            }
            State::Cleared { until_ms, .. } if now_ms >= until_ms => {
                self.state = State::Idle;
                None
            }
            State::Idle | State::Cleared { .. } => None,
        }
    }

    /// Whether the copy with this change count (or a newer one) was reported.
    /// The paste guard uses it to wait for a copy that is still being scanned.
    pub fn has_seen(&self, change_count: i64) -> bool {
        self.last_seen_change_count
            .is_some_and(|seen| seen >= change_count)
    }

    /// The pattern flagged for the copy that is on the clipboard now, if any.
    /// Used by the paste guard; a newer, unflagged copy returns `None`.
    /// The guard is part of what a pause turns off, so a pause also returns `None`.
    pub fn guarded_pattern(&self, current_change_count: i64, now_ms: u64) -> Option<Pattern> {
        if self.is_paused(now_ms) {
            return None;
        }
        self.armed_pattern(current_change_count)
    }

    pub fn armed_pattern(&self, current_change_count: i64) -> Option<Pattern> {
        match self.state {
            State::Armed {
                change_count,
                pattern,
                ..
            } if change_count == current_change_count => Some(pattern),
            _ => None,
        }
    }

    /// "Clear now": the change count to clear, if the flagged copy is still current.
    pub fn request_clear(&self, current_change_count: i64) -> Option<i64> {
        match self.state {
            State::Armed { change_count, .. } if change_count == current_change_count => {
                Some(change_count)
            }
            _ => None,
        }
    }

    /// Reports that the shell cleared the pasteboard. `new_change_count` is
    /// the count after clearing, so the clear itself is not taken for a copy.
    pub fn did_clear(
        &mut self,
        cleared_change_count: i64,
        new_change_count: i64,
        now_ms: u64,
    ) -> GuardStatus {
        if let State::Armed {
            change_count,
            pattern,
            ..
        } = self.state
            && change_count == cleared_change_count
        {
            self.state = State::Cleared {
                pattern,
                until_ms: now_ms.saturating_add(CLEARED_DISPLAY_MS),
            };
        }
        self.last_seen_change_count = Some(
            self.last_seen_change_count
                .map_or(new_change_count, |seen| max(seen, new_change_count)),
        );
        self.status(now_ms)
    }

    pub fn status(&self, now_ms: u64) -> GuardStatus {
        let (state, pattern, remaining_ms) = match self.state {
            State::Idle => (GuardState::Idle, None, 0),
            State::Armed {
                pattern,
                clears_at_ms,
                ..
            } => (
                GuardState::Armed,
                Some(pattern),
                clears_at_ms.saturating_sub(now_ms),
            ),
            State::Cleared { pattern, .. } => (GuardState::Cleared, Some(pattern), 0),
        };
        GuardStatus {
            state,
            pattern_name: pattern.map(|p| p.name().to_owned()),
            pattern_label: pattern.map(|p| p.label().to_owned()),
            remaining_ms,
            paused: self.is_paused(now_ms),
            pause_remaining_ms: match self.paused_until_ms {
                Some(until) if until != u64::MAX && now_ms < until => Some(until - now_ms),
                _ => None,
            },
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const AFTER: u64 = 30_000;
    const TOKEN: &str = concat!("gh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0");

    fn armed_at(change_count: i64, now: u64) -> Policy {
        let mut policy = Policy::new(AFTER);
        let status = policy.on_copy(change_count, Some(TOKEN), false, now);
        assert_eq!(status.state, GuardState::Armed);
        policy
    }

    #[test]
    fn starts_idle() {
        let policy = Policy::new(AFTER);
        assert_eq!(policy.status(0).state, GuardState::Idle);
    }

    #[test]
    fn arms_on_secret_with_full_countdown() {
        let mut policy = Policy::new(AFTER);
        let status = policy.on_copy(1, Some(TOKEN), false, 1_000);
        assert_eq!(status.state, GuardState::Armed);
        assert_eq!(status.pattern_name.as_deref(), Some("github_token"));
        assert_eq!(status.pattern_label.as_deref(), Some("GitHub token"));
        assert_eq!(status.remaining_ms, AFTER);
    }

    #[test]
    fn ordinary_text_stays_idle() {
        let mut policy = Policy::new(AFTER);
        let status = policy.on_copy(1, Some("lunch at noon?"), false, 0);
        assert_eq!(status.state, GuardState::Idle);
        assert_eq!(status.pattern_name, None);
    }

    #[test]
    fn concealed_copy_is_not_scanned() {
        let mut policy = Policy::new(AFTER);
        assert_eq!(
            policy.on_copy(1, Some(TOKEN), true, 0).state,
            GuardState::Idle
        );
    }

    #[test]
    fn no_text_stays_idle() {
        let mut policy = Policy::new(AFTER);
        assert_eq!(policy.on_copy(1, None, false, 0).state, GuardState::Idle);
    }

    #[test]
    fn countdown_decreases() {
        let policy = armed_at(1, 0);
        assert_eq!(policy.status(12_000).remaining_ms, 18_000);
        assert_eq!(policy.status(40_000).remaining_ms, 0);
    }

    #[test]
    fn requests_clear_only_after_timeout() {
        let mut policy = armed_at(7, 0);
        assert_eq!(policy.tick(7, AFTER - 1), None);
        assert_eq!(policy.tick(7, AFTER), Some(7));
    }

    #[test]
    fn newer_copy_cancels_the_clear() {
        let mut policy = armed_at(7, 0);
        // The poller has seen change 8 but not yet reported it.
        assert_eq!(policy.tick(8, AFTER + 1), None);
        assert_eq!(policy.status(AFTER + 1).state, GuardState::Idle);
    }

    #[test]
    fn newer_ordinary_copy_disarms() {
        let mut policy = armed_at(7, 0);
        let status = policy.on_copy(8, Some("just a note"), false, 1_000);
        assert_eq!(status.state, GuardState::Idle);
        assert_eq!(policy.tick(8, AFTER + 1), None);
    }

    #[test]
    fn newer_secret_restarts_the_timer() {
        let mut policy = armed_at(7, 0);
        let status = policy.on_copy(8, Some(TOKEN), false, 10_000);
        assert_eq!(status.remaining_ms, AFTER);
        assert_eq!(policy.tick(8, AFTER), None);
        assert_eq!(policy.tick(8, 10_000 + AFTER), Some(8));
    }

    #[test]
    fn stale_report_is_ignored() {
        let mut policy = armed_at(8, 0);
        let status = policy.on_copy(7, Some("older copy"), false, 100);
        assert_eq!(status.state, GuardState::Armed);
        let status = policy.on_copy(8, Some("duplicate report"), false, 100);
        assert_eq!(status.state, GuardState::Armed);
    }

    #[test]
    fn did_clear_shows_cleared_then_idle() {
        let mut policy = armed_at(7, 0);
        assert_eq!(policy.tick(7, AFTER), Some(7));
        let status = policy.did_clear(7, 8, AFTER);
        assert_eq!(status.state, GuardState::Cleared);
        assert_eq!(status.pattern_name.as_deref(), Some("github_token"));
        assert_eq!(policy.tick(8, AFTER + CLEARED_DISPLAY_MS - 1), None);
        assert_eq!(
            policy.status(AFTER + CLEARED_DISPLAY_MS - 1).state,
            GuardState::Cleared
        );
        policy.tick(8, AFTER + CLEARED_DISPLAY_MS);
        assert_eq!(
            policy.status(AFTER + CLEARED_DISPLAY_MS).state,
            GuardState::Idle
        );
    }

    #[test]
    fn the_clear_itself_is_not_reported_as_a_copy() {
        let mut policy = armed_at(7, 0);
        policy.did_clear(7, 8, AFTER);
        // If the shell still reports change 8, it is ignored.
        let status = policy.on_copy(8, None, false, AFTER + 10);
        assert_eq!(status.state, GuardState::Cleared);
    }

    #[test]
    fn did_clear_for_a_different_copy_changes_nothing() {
        let mut policy = armed_at(9, 0);
        let status = policy.did_clear(7, 8, 1_000);
        assert_eq!(status.state, GuardState::Armed);
    }

    #[test]
    fn clear_now_only_for_the_current_flagged_copy() {
        let mut policy = Policy::new(AFTER);
        assert_eq!(policy.request_clear(1), None);
        policy.on_copy(1, Some(TOKEN), false, 0);
        assert_eq!(policy.request_clear(1), Some(1));
        assert_eq!(policy.request_clear(2), None);
    }

    #[test]
    fn has_seen_tracks_reported_copies_and_clears() {
        let mut policy = Policy::new(AFTER);
        assert!(!policy.has_seen(1));
        policy.on_copy(1, Some("note"), false, 0);
        assert!(policy.has_seen(1));
        assert!(!policy.has_seen(2));
        policy.on_copy(2, Some(TOKEN), false, 0);
        policy.did_clear(2, 3, AFTER);
        assert!(policy.has_seen(3));
    }

    #[test]
    fn armed_pattern_only_for_the_current_flagged_copy() {
        let mut policy = Policy::new(AFTER);
        assert_eq!(policy.armed_pattern(1), None);
        policy.on_copy(1, Some(TOKEN), false, 0);
        assert_eq!(policy.armed_pattern(1), Some(Pattern::GitHubToken));
        assert_eq!(policy.armed_pattern(2), None);
        policy.did_clear(1, 2, AFTER);
        assert_eq!(policy.armed_pattern(2), None);
    }

    #[test]
    fn huge_now_does_not_overflow() {
        let mut policy = Policy::new(u64::MAX);
        let status = policy.on_copy(1, Some(TOKEN), false, u64::MAX - 5);
        assert_eq!(status.remaining_ms, 5);
        assert_eq!(policy.tick(1, u64::MAX), Some(1));
    }

    #[test]
    fn pause_skips_new_copies() {
        let mut policy = Policy::new(AFTER);
        policy.pause(None);
        let status = policy.on_copy(1, Some(TOKEN), false, 0);
        assert_eq!(status.state, GuardState::Idle);
        assert!(status.paused);
        assert_eq!(status.pause_remaining_ms, None);
        // The copy still counts as seen, so a held paste is not left waiting.
        assert!(policy.has_seen(1));
    }

    #[test]
    fn pause_still_clears_a_secret_flagged_before_it() {
        let mut policy = armed_at(1, 0);
        policy.pause(None);
        assert_eq!(policy.tick(1, AFTER), Some(1));
    }

    #[test]
    fn pause_turns_off_the_paste_guard() {
        let mut policy = armed_at(1, 0);
        assert_eq!(policy.guarded_pattern(1, 10), Some(Pattern::GitHubToken));
        policy.pause(Some(1_000));
        assert_eq!(policy.guarded_pattern(1, 10), None);
        assert_eq!(policy.guarded_pattern(1, 1_000), Some(Pattern::GitHubToken));
    }

    #[test]
    fn timed_pause_ends_by_itself() {
        let mut policy = Policy::new(AFTER);
        policy.pause(Some(60_000));
        let status = policy.status(15_000);
        assert!(status.paused);
        assert_eq!(status.pause_remaining_ms, Some(45_000));
        assert_eq!(
            policy.on_copy(1, Some(TOKEN), false, 59_999).state,
            GuardState::Idle
        );

        assert_eq!(policy.tick(1, 60_000), None);
        assert!(!policy.status(60_000).paused);
        assert_eq!(
            policy.on_copy(2, Some(TOKEN), false, 60_001).state,
            GuardState::Armed
        );
    }

    #[test]
    fn resume_flags_again() {
        let mut policy = Policy::new(AFTER);
        policy.pause(None);
        assert!(policy.is_paused(u64::MAX - 1));
        policy.resume();
        assert!(!policy.status(0).paused);
        assert_eq!(
            policy.on_copy(1, Some(TOKEN), false, 0).state,
            GuardState::Armed
        );
    }

    #[test]
    fn new_timer_applies_to_the_next_copy_only() {
        let mut policy = armed_at(1, 0);
        policy.set_clear_after_ms(5_000);
        assert_eq!(policy.tick(1, 5_000), None);
        assert_eq!(
            policy.on_copy(2, Some(TOKEN), false, 10_000).remaining_ms,
            5_000
        );
        assert_eq!(policy.tick(2, 15_000), Some(2));
    }

    #[test]
    fn status_debug_never_holds_text() {
        let mut policy = Policy::new(AFTER);
        policy.on_copy(1, Some(TOKEN), false, 0);
        let rendered = format!("{policy:?} {:?}", policy.status(0));
        assert!(!rendered.contains("EXAMPLE"), "{rendered}");
    }
}
