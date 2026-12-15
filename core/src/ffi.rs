//! The surface Swift sees, exported through UniFFI.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use crate::paste::{self, Allowlist, PasteDecision};
use crate::policy::{GuardStatus, Policy};

/// Thread-safe handle on the arm/clear policy and the paste allowlist. The
/// shell may report copies from a background queue and tick from the main thread.
#[derive(uniffi::Object)]
pub struct ClipboardGuard {
    policy: Mutex<Policy>,
    allowlist: Mutex<Allowlist>,
}

// Neither lock guards invariants a panic could break halfway, so a poisoned
// lock is used as is. Lock order where both are needed: policy, then allowlist.
fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

impl ClipboardGuard {
    fn policy(&self) -> MutexGuard<'_, Policy> {
        lock(&self.policy)
    }

    fn allowlist(&self) -> MutexGuard<'_, Allowlist> {
        lock(&self.allowlist)
    }
}

#[uniffi::export]
impl ClipboardGuard {
    /// `allowlist` is the stored list of bundle ids; `None` means the defaults.
    #[uniffi::constructor]
    pub fn new(clear_after_ms: u64, allowlist: Option<Vec<String>>) -> Arc<Self> {
        let allowlist = allowlist.map_or_else(Allowlist::with_defaults, Allowlist::from_ids);
        Arc::new(Self {
            policy: Mutex::new(Policy::new(clear_after_ms)),
            allowlist: Mutex::new(allowlist),
        })
    }

    /// Scans `text` (then drops it) and arms if it holds a secret.
    pub fn on_copy(
        &self,
        change_count: i64,
        text: Option<String>,
        concealed: bool,
        now_ms: u64,
    ) -> GuardStatus {
        self.policy()
            .on_copy(change_count, text.as_deref(), concealed, now_ms)
    }

    /// Returns the change count to clear once the timer has run out.
    pub fn tick(&self, current_change_count: i64, now_ms: u64) -> Option<i64> {
        self.policy().tick(current_change_count, now_ms)
    }

    /// "Clear now": the change count to clear, if the flagged copy is still current.
    pub fn request_clear(&self, current_change_count: i64) -> Option<i64> {
        self.policy().request_clear(current_change_count)
    }

    pub fn did_clear(
        &self,
        cleared_change_count: i64,
        new_change_count: i64,
        now_ms: u64,
    ) -> GuardStatus {
        self.policy()
            .did_clear(cleared_change_count, new_change_count, now_ms)
    }

    pub fn status(&self, now_ms: u64) -> GuardStatus {
        self.policy().status(now_ms)
    }

    /// Changes the timer for copies flagged from now on.
    pub fn set_clear_after_ms(&self, clear_after_ms: u64) {
        self.policy().set_clear_after_ms(clear_after_ms);
    }

    pub fn clear_after_ms(&self) -> u64 {
        self.policy().clear_after_ms()
    }

    /// Pauses detection and the paste guard until `until_ms` (monotonic), or
    /// until [`ClipboardGuard::resume`] when `None`.
    pub fn pause(&self, until_ms: Option<u64>) {
        self.policy().pause(until_ms);
    }

    pub fn resume(&self) {
        self.policy().resume();
    }

    /// Whether the copy with this change count has been reported and scanned.
    pub fn has_seen(&self, change_count: i64) -> bool {
        self.policy().has_seen(change_count)
    }

    /// Cmd+V was pressed with `target_bundle_id` in front: pass or warn.
    pub fn on_paste(
        &self,
        target_bundle_id: Option<String>,
        current_change_count: i64,
        now_ms: u64,
    ) -> PasteDecision {
        let armed = self.policy().guarded_pattern(current_change_count, now_ms);
        paste::decide(armed, target_bundle_id.as_deref(), &self.allowlist())
    }

    /// "Always allow here". Returns the updated list for the shell to store.
    pub fn allow_always(&self, bundle_id: String) -> Vec<String> {
        let mut allowlist = self.allowlist();
        allowlist.add(&bundle_id);
        allowlist.ids()
    }

    /// Returns the updated list for the shell to store.
    pub fn remove_from_allowlist(&self, bundle_id: String) -> Vec<String> {
        let mut allowlist = self.allowlist();
        allowlist.remove(&bundle_id);
        allowlist.ids()
    }

    /// Restores the default list and returns it.
    pub fn reset_allowlist(&self) -> Vec<String> {
        let mut allowlist = self.allowlist();
        *allowlist = Allowlist::with_defaults();
        allowlist.ids()
    }

    pub fn allowlist_ids(&self) -> Vec<String> {
        self.allowlist().ids()
    }
}

/// The default clear timeout, so the shell does not hard-code its own.
#[uniffi::export]
pub fn default_clear_after_ms() -> u64 {
    crate::policy::DEFAULT_CLEAR_AFTER_MS
}
