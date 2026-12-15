//! dwindle-core: secret detection, policy and timers. No OS calls live here.

mod detector;
mod ffi;
mod paste;
mod policy;

pub use detector::{Finding, MAX_SCAN_BYTES, Pattern, detect};
pub use ffi::{ClipboardGuard, default_clear_after_ms};
pub use paste::{Allowlist, DEFAULT_ALLOWLIST, PasteDecision, decide};
pub use policy::{CLEARED_DISPLAY_MS, DEFAULT_CLEAR_AFTER_MS, GuardState, GuardStatus, Policy};

uniffi::setup_scaffolding!();
