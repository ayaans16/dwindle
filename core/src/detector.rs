//! Prefix and shape rules for known secret formats (PRD F1).
//!
//! [`detect`] never returns or keeps any part of its input: a [`Finding`] only
//! names the pattern that matched. Each rule is a small byte scanner rather than
//! a regex, so there is no dependency and the cost stays linear in the input.
//!
//! Secrets are found anywhere in the text, not only when the whole copy is a
//! token, so `export GITHUB_TOKEN=ghp_...` or a JSON blob is still flagged. A
//! token must start at a boundary: the byte before its prefix must not be a
//! letter, digit, `_` or `-`. Treating `-` as part of a word keeps the scan
//! linear: no prefix can start inside another token's run, so every byte is
//! looked at a bounded number of times even for input like `sk-sk-sk-...`.

use std::fmt;

/// Text longer than this many bytes is not scanned (PRD: larger copies are skipped).
pub const MAX_SCAN_BYTES: usize = 64 * 1024;

/// A secret format the detector knows.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Pattern {
    /// `-----BEGIN ... PRIVATE KEY-----` followed by key material.
    PemPrivateKey,
    /// Fine-grained personal access token: `github_pat_...`.
    GitHubFineGrainedPat,
    /// Classic GitHub tokens: `ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_` plus 36 characters.
    GitHubToken,
    /// AWS access key ID: `AKIA`, `ASIA`, `ABIA` or `ACCA` plus 16 base32 characters.
    AwsAccessKeyId,
    /// Slack bot, user, app and configuration tokens (`xoxb-`, `xoxp-`, `xapp-`, ...).
    SlackToken,
    /// Stripe live secret or restricted key: `sk_live_` or `rk_live_`.
    StripeLiveKey,
    /// Anthropic API or admin key: `sk-ant-...`.
    AnthropicApiKey,
    /// OpenAI project, service-account, admin or legacy key.
    OpenAiApiKey,
    /// JSON Web Token: three base64url segments, the first two starting with `eyJ`.
    Jwt,
    /// Google API key: `AIza` plus 35 characters.
    GoogleApiKey,
    /// Discord bot token: base64 user id, timestamp and HMAC, dot-separated.
    DiscordBotToken,
    /// Database connection URL with a password in its userinfo.
    DatabaseUrlWithPassword,
    /// Generic fallback: `API_TOKEN=...`, `"password": "..."` and the like, where
    /// the key names a secret and the value looks like a real one.
    KeyValueSecret,
}

impl Pattern {
    /// Every pattern, in the order the detector tries them.
    pub const ALL: [Pattern; 13] = [
        Pattern::PemPrivateKey,
        Pattern::GitHubFineGrainedPat,
        Pattern::GitHubToken,
        Pattern::AwsAccessKeyId,
        Pattern::SlackToken,
        Pattern::StripeLiveKey,
        Pattern::AnthropicApiKey,
        Pattern::OpenAiApiKey,
        Pattern::Jwt,
        Pattern::GoogleApiKey,
        Pattern::DiscordBotToken,
        Pattern::DatabaseUrlWithPassword,
        Pattern::KeyValueSecret,
    ];

    /// Stable identifier, safe to log and show in the UI.
    pub const fn name(self) -> &'static str {
        match self {
            Pattern::PemPrivateKey => "pem_private_key",
            Pattern::GitHubFineGrainedPat => "github_fine_grained_pat",
            Pattern::GitHubToken => "github_token",
            Pattern::AwsAccessKeyId => "aws_access_key_id",
            Pattern::SlackToken => "slack_token",
            Pattern::StripeLiveKey => "stripe_live_key",
            Pattern::AnthropicApiKey => "anthropic_api_key",
            Pattern::OpenAiApiKey => "openai_api_key",
            Pattern::Jwt => "jwt",
            Pattern::GoogleApiKey => "google_api_key",
            Pattern::DiscordBotToken => "discord_bot_token",
            Pattern::DatabaseUrlWithPassword => "database_url_with_password",
            Pattern::KeyValueSecret => "key_value_secret",
        }
    }

    /// Human-readable name for menus and notifications.
    pub const fn label(self) -> &'static str {
        match self {
            Pattern::PemPrivateKey => "Private key",
            Pattern::GitHubFineGrainedPat => "GitHub fine-grained token",
            Pattern::GitHubToken => "GitHub token",
            Pattern::AwsAccessKeyId => "AWS access key ID",
            Pattern::SlackToken => "Slack token",
            Pattern::StripeLiveKey => "Stripe live key",
            Pattern::AnthropicApiKey => "Anthropic API key",
            Pattern::OpenAiApiKey => "OpenAI API key",
            Pattern::Jwt => "JSON Web Token",
            Pattern::GoogleApiKey => "Google API key",
            Pattern::DiscordBotToken => "Discord bot token",
            Pattern::DatabaseUrlWithPassword => "Database URL with password",
            Pattern::KeyValueSecret => "Password or token",
        }
    }

    fn matches(self, text: &str) -> bool {
        match self {
            Pattern::PemPrivateKey => pem_private_key(text),
            Pattern::GitHubFineGrainedPat => github_fine_grained_pat(text),
            Pattern::GitHubToken => github_token(text),
            Pattern::AwsAccessKeyId => aws_access_key_id(text),
            Pattern::SlackToken => slack_token(text),
            Pattern::StripeLiveKey => stripe_live_key(text),
            Pattern::AnthropicApiKey => anthropic_api_key(text),
            Pattern::OpenAiApiKey => openai_api_key(text),
            Pattern::Jwt => jwt(text),
            Pattern::GoogleApiKey => google_api_key(text),
            Pattern::DiscordBotToken => discord_bot_token(text),
            Pattern::DatabaseUrlWithPassword => database_url_with_password(text),
            Pattern::KeyValueSecret => key_value_secret(text),
        }
    }
}

impl fmt::Display for Pattern {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.name())
    }
}

/// The result of a positive detection. Carries the pattern only, never any of
/// the scanned text, so it is safe to log, display or keep in history.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Finding {
    pub pattern: Pattern,
}

impl Finding {
    pub const fn pattern_name(&self) -> &'static str {
        self.pattern.name()
    }
}

/// Returns the first known secret format found in `text`, or `None`.
///
/// Text over [`MAX_SCAN_BYTES`] is skipped and returns `None`. When several
/// formats are present, the first in [`Pattern::ALL`] order wins.
pub fn detect(text: &str) -> Option<Finding> {
    if text.len() > MAX_SCAN_BYTES {
        return None;
    }
    Pattern::ALL
        .into_iter()
        .find(|pattern| pattern.matches(text))
        .map(|pattern| Finding { pattern })
}

// ---------------------------------------------------------------------------
// Scanning helpers

fn is_word(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

fn is_alnum(b: u8) -> bool {
    b.is_ascii_alphanumeric()
}

fn is_base64url(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_' || b == b'-'
}

/// Byte offsets just past each occurrence of `prefix` that starts at a token
/// boundary (not preceded by a base64url byte; see the module docs).
fn bodies_after<'a>(text: &'a str, prefix: &'a str) -> impl Iterator<Item = usize> + 'a {
    let bytes = text.as_bytes();
    text.match_indices(prefix)
        .filter(move |&(i, _)| i == 0 || !is_base64url(bytes[i - 1]))
        .map(move |(i, _)| i + prefix.len())
}

/// Length of the run of bytes from `start` that satisfy `pred`.
fn run_len(bytes: &[u8], start: usize, pred: impl Fn(u8) -> bool) -> usize {
    bytes[start..].iter().take_while(|&&b| pred(b)).count()
}

/// True if any `prefix` in `prefixes` is followed by a run of at least `min` bytes matching `pred`.
fn prefixed_run(text: &str, prefixes: &[&str], min: usize, pred: fn(u8) -> bool) -> bool {
    let bytes = text.as_bytes();
    prefixes
        .iter()
        .any(|p| bodies_after(text, p).any(|s| run_len(bytes, s, pred) >= min))
}

fn contains(haystack: &[u8], needle: &[u8]) -> bool {
    haystack.windows(needle.len()).any(|w| w == needle)
}

// ---------------------------------------------------------------------------
// Rules

const PEM_BEGIN: &str = "-----BEGIN ";
const PEM_DASHES: &[u8] = b"-----";
/// Base64 characters needed after the header before a block counts as key
/// material. A bare header copied from documentation is not flagged.
const PEM_MIN_BODY: usize = 64;

fn pem_private_key(text: &str) -> bool {
    let bytes = text.as_bytes();
    text.match_indices(PEM_BEGIN).any(|(i, _)| {
        let label_start = i + PEM_BEGIN.len();
        let label_len = run_len(bytes, label_start, |b| {
            b.is_ascii_uppercase() || b.is_ascii_digit() || b == b' '
        });
        let label = &bytes[label_start..label_start + label_len];
        let after_label = label_start + label_len;
        (label.ends_with(b"PRIVATE KEY") || label.ends_with(b"PRIVATE KEY BLOCK"))
            && bytes[after_label..].starts_with(PEM_DASHES)
            && has_key_body(&bytes[after_label + PEM_DASHES.len()..])
    })
}

/// Counts base64 characters up to the next `-----` (the END line or another
/// header). Whitespace and legacy `Proc-Type:` style headers are passed over.
fn has_key_body(rest: &[u8]) -> bool {
    let mut count = 0;
    for (i, &b) in rest.iter().enumerate() {
        if rest[i..].starts_with(PEM_DASHES) {
            return false;
        }
        if b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=') {
            count += 1;
            if count >= PEM_MIN_BODY {
                return true;
            }
        }
    }
    false
}

/// `github_pat_` + 22 + `_` + 59 characters today (82). Allow some drift.
fn github_fine_grained_pat(text: &str) -> bool {
    prefixed_run(text, &["github_pat_"], 70, is_word)
}

fn github_token(text: &str) -> bool {
    const BODY: usize = 36;
    let bytes = text.as_bytes();
    ["ghp_", "gho_", "ghu_", "ghs_", "ghr_"].iter().any(|p| {
        bodies_after(text, p).any(|s| {
            run_len(bytes, s, is_alnum) == BODY && bytes.get(s + BODY).is_none_or(|&b| !is_word(b))
        })
    })
}

fn aws_access_key_id(text: &str) -> bool {
    const BODY: usize = 16;
    let bytes = text.as_bytes();
    let base32 = |b: u8| b.is_ascii_uppercase() || (b'2'..=b'7').contains(&b);
    ["AKIA", "ASIA", "ABIA", "ACCA"].iter().any(|p| {
        bodies_after(text, p).any(|s| {
            run_len(bytes, s, is_alnum) == BODY && bytes[s..s + BODY].iter().all(|&b| base32(b))
        })
    })
}

/// Slack tokens are dash-separated and start with a numeric segment,
/// e.g. `xoxb-<team id>-<bot id>-<secret>` or `xapp-1-<app id>-...`.
fn slack_token(text: &str) -> bool {
    const PREFIXES: [&str; 7] = [
        "xoxb-", "xoxp-", "xoxa-", "xoxr-", "xoxs-", "xoxe-", "xapp-",
    ];
    let bytes = text.as_bytes();
    PREFIXES.iter().any(|p| {
        bodies_after(text, p).any(|s| {
            let len = run_len(bytes, s, |b| b.is_ascii_alphanumeric() || b == b'-');
            let body = &bytes[s..s + len];
            let first = body.split(|&b| b == b'-').next().unwrap_or_default();
            len >= 20
                && body.contains(&b'-')
                && !first.is_empty()
                && first.iter().all(u8::is_ascii_digit)
        })
    })
}

fn stripe_live_key(text: &str) -> bool {
    prefixed_run(text, &["sk_live_", "rk_live_"], 20, is_alnum)
}

fn anthropic_api_key(text: &str) -> bool {
    prefixed_run(text, &["sk-ant-"], 32, is_base64url)
}

/// `T3BlbkFJ` is base64 for "OpenAI" and sits inside OpenAI-issued keys.
const OPENAI_MARKER: &[u8] = b"T3BlbkFJ";

fn openai_api_key(text: &str) -> bool {
    if prefixed_run(
        text,
        &["sk-proj-", "sk-svcacct-", "sk-admin-"],
        32,
        is_base64url,
    ) {
        return true;
    }
    // Legacy user keys: `sk-` + 48 alphanumerics, or any long `sk-` key carrying the marker.
    let bytes = text.as_bytes();
    bodies_after(text, "sk-").any(|s| {
        let len = run_len(bytes, s, is_base64url);
        run_len(bytes, s, is_alnum) == 48
            || (len >= 32 && contains(&bytes[s..s + len], OPENAI_MARKER))
    })
}

/// `header.payload.signature`, base64url, header and payload being JSON objects (`eyJ` = `{"`).
fn jwt(text: &str) -> bool {
    const MIN_SEGMENT: usize = 10;
    const MIN_SIGNATURE: usize = 16;
    let bytes = text.as_bytes();
    bodies_after(text, "eyJ").any(|after_prefix| {
        let header_start = after_prefix - "eyJ".len();
        let header_len = run_len(bytes, header_start, is_base64url);
        let header_end = header_start + header_len;
        if header_len < MIN_SEGMENT || bytes.get(header_end) != Some(&b'.') {
            return false;
        }
        let payload_start = header_end + 1;
        let payload_len = run_len(bytes, payload_start, is_base64url);
        let payload_end = payload_start + payload_len;
        if payload_len < MIN_SEGMENT
            || !bytes[payload_start..].starts_with(b"eyJ")
            || bytes.get(payload_end) != Some(&b'.')
        {
            return false;
        }
        run_len(bytes, payload_end + 1, is_base64url) >= MIN_SIGNATURE
    })
}

/// `AIza` + exactly 35 base64url characters.
fn google_api_key(text: &str) -> bool {
    const BODY: usize = 35;
    let bytes = text.as_bytes();
    bodies_after(text, "AIza").any(|s| run_len(bytes, s, is_base64url) == BODY)
}

/// `<user id>.<timestamp>.<hmac>`, base64url. The first segment is the bot's
/// user id (a 17 to 20 digit snowflake) in base64, which is what keeps this
/// rule from matching other dotted strings: it is decoded and must be digits.
fn discord_bot_token(text: &str) -> bool {
    let bytes = text.as_bytes();
    let mut start = 0;
    while start < bytes.len() {
        let len = run_len(bytes, start, is_base64url);
        if len == 0 {
            start += 1;
            continue;
        }
        // Each run is visited once, so the scan stays linear.
        let after_dot = start > 0 && bytes[start - 1] == b'.';
        if !after_dot && is_discord_token_at(bytes, start, len) {
            return true;
        }
        start += len;
    }
    false
}

fn is_discord_token_at(bytes: &[u8], start: usize, id_len: usize) -> bool {
    let id = &bytes[start..start + id_len];
    if !(23..=28).contains(&id_len)
        || !matches!(id[0], b'M' | b'N' | b'O')
        || bytes.get(start + id_len) != Some(&b'.')
        || !decodes_to_snowflake(id)
    {
        return false;
    }
    let timestamp_start = start + id_len + 1;
    let timestamp_len = run_len(bytes, timestamp_start, is_base64url);
    if !(6..=7).contains(&timestamp_len)
        || bytes.get(timestamp_start + timestamp_len) != Some(&b'.')
    {
        return false;
    }
    let hmac_len = run_len(bytes, timestamp_start + timestamp_len + 1, is_base64url);
    (27..=40).contains(&hmac_len)
}

fn base64_value(b: u8) -> Option<u32> {
    match b {
        b'A'..=b'Z' => Some(u32::from(b - b'A')),
        b'a'..=b'z' => Some(u32::from(b - b'a') + 26),
        b'0'..=b'9' => Some(u32::from(b - b'0') + 52),
        b'+' | b'-' => Some(62),
        b'/' | b'_' => Some(63),
        _ => None,
    }
}

/// True if `segment` is unpadded base64 of 17 to 20 ASCII digits with no
/// leading zero. Only the decoded digit count is kept, never the bytes.
fn decodes_to_snowflake(segment: &[u8]) -> bool {
    let mut digits = 0;
    let mut acc: u32 = 0;
    let mut bits = 0;
    for &b in segment {
        let Some(value) = base64_value(b) else {
            return false;
        };
        acc = (acc << 6) | value;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            let byte = (acc >> bits) as u8;
            acc &= (1 << bits) - 1;
            if !byte.is_ascii_digit() || (digits == 0 && byte == b'0') {
                return false;
            }
            digits += 1;
        }
    }
    (17..=20).contains(&digits)
}

/// Schemes counted as database URLs. A `+driver` suffix (`postgresql+psycopg2`,
/// `mongodb+srv`) is ignored when comparing.
const DB_SCHEMES: [&str; 14] = [
    "postgres",
    "postgresql",
    "mysql",
    "mariadb",
    "mongodb",
    "redis",
    "rediss",
    "amqp",
    "amqps",
    "mssql",
    "sqlserver",
    "cockroachdb",
    "clickhouse",
    "oracle",
];

fn database_url_with_password(text: &str) -> bool {
    let bytes = text.as_bytes();
    text.match_indices("://").any(|(i, _)| {
        let is_scheme_byte = |b: u8| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'.' | b'-');
        let scheme_start = bytes[..i]
            .iter()
            .rposition(|&b| !is_scheme_byte(b))
            .map_or(0, |p| p + 1);
        let scheme = &bytes[scheme_start..i];
        let base = scheme.split(|&b| b == b'+').next().unwrap_or_default();
        if !DB_SCHEMES
            .iter()
            .any(|s| s.as_bytes().eq_ignore_ascii_case(base))
        {
            return false;
        }

        let authority_start = i + "://".len();
        let authority_len = bytes[authority_start..]
            .iter()
            .position(|&b| {
                b.is_ascii_whitespace()
                    || matches!(b, b'/' | b'?' | b'#' | b'"' | b'\'' | b'`' | b'<' | b'>')
            })
            .unwrap_or(bytes.len() - authority_start);
        let authority = &bytes[authority_start..authority_start + authority_len];
        let Some(at) = authority.iter().rposition(|&b| b == b'@') else {
            return false;
        };
        let userinfo = &authority[..at];
        let Some(colon) = userinfo.iter().position(|&b| b == b':') else {
            return false;
        };
        let password = &userinfo[colon + 1..];
        !password.is_empty() && !is_placeholder(password)
    })
}

/// Template variables and masked values, e.g. `${DB_PASSWORD}`, `{{pass}}`, `****`.
fn is_placeholder(password: &[u8]) -> bool {
    matches!(password[0], b'$' | b'{' | b'[') || password.iter().all(|&b| b == b'*')
}

// ---------------------------------------------------------------------------
// Generic fallback (PRD F2): KEY=value lines

/// A key counts when, lowercased with `_`, `-` and `.` removed, it ends with
/// one of these. "Ends with" rather than "contains" keeps out `max_tokens`,
/// `tokenizer` and `password_hash`.
const SECRET_KEY_SUFFIXES: [&[u8]; 8] = [
    b"token",
    b"secret",
    b"password",
    b"passwd",
    b"apikey",
    b"secretkey",
    b"accesskey",
    b"privatekey",
];
const KV_MAX_KEY: usize = 64;
const KV_MIN_VALUE: usize = 8;
const KV_MAX_VALUE: usize = 256;
/// Values containing these (any case) are documentation, not secrets.
const KV_PLACEHOLDER_WORDS: [&[u8]; 8] = [
    b"example",
    b"changeme",
    b"placeholder",
    b"redacted",
    b"your",
    b"xxxx",
    b"dummy",
    b"sample",
];

fn is_key_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-' | b'.')
}

/// Matches `KEY=value`, `KEY: value`, `"KEY": "value"`, `KEY := value` and
/// `'KEY' => 'value'`. The value must be 8 to 256 characters with no spaces,
/// hold both a letter and a digit, and not look like a placeholder, a
/// variable reference or code.
fn key_value_secret(text: &str) -> bool {
    let bytes = text.as_bytes();
    let mut start = 0;
    while start < bytes.len() {
        let len = run_len(bytes, start, is_key_byte);
        if len == 0 {
            start += 1;
            continue;
        }
        // Each key run is visited once and its value read is bounded, so the scan stays linear.
        if len <= KV_MAX_KEY
            && names_a_secret(&bytes[start..start + len])
            && secret_value_follows(bytes, start + len)
        {
            return true;
        }
        start += len;
    }
    false
}

fn names_a_secret(key: &[u8]) -> bool {
    let mut normalized = [0u8; KV_MAX_KEY];
    let mut n = 0;
    for &b in key {
        if b.is_ascii_alphanumeric() {
            normalized[n] = b.to_ascii_lowercase();
            n += 1;
        }
    }
    let normalized = &normalized[..n];
    SECRET_KEY_SUFFIXES
        .iter()
        .any(|suffix| normalized.ends_with(suffix))
}

fn secret_value_follows(bytes: &[u8], mut i: usize) -> bool {
    let skip_blanks = |mut i: usize| {
        while bytes.get(i).is_some_and(|&b| b == b' ' || b == b'\t') {
            i += 1;
        }
        i
    };
    // A quoted key: `"password": ...`.
    if matches!(bytes.get(i), Some(b'"' | b'\'')) {
        i += 1;
    }
    i = skip_blanks(i);
    // `=`, `:`, `:=` or `=>`, but not `==`.
    let colon = bytes.get(i) == Some(&b':');
    match (bytes.get(i), bytes.get(i + 1)) {
        (Some(b'='), Some(b'=')) => return false,
        (Some(b'='), Some(b'>')) | (Some(b':'), Some(b'=')) => i += 2,
        (Some(b'=' | b':'), _) => i += 1,
        _ => return false,
    }
    let colon = colon && bytes.get(i - 1) == Some(&b':');
    i = skip_blanks(i);

    let value = match bytes.get(i) {
        Some(&quote @ (b'"' | b'\'' | b'`')) => {
            let body = &bytes[i + 1..];
            let limit = body.len().min(KV_MAX_VALUE + 1);
            match body[..limit].iter().position(|&b| b == quote) {
                Some(end) => &body[..end],
                None => return false,
            }
        }
        _ => {
            // Bounded, so a run of `token=token=...` is not read to the end from every key.
            let len = bytes[i..]
                .iter()
                .take(KV_MAX_VALUE + 1)
                .take_while(|&&b| b.is_ascii_graphic() && !b",;&()[]{}<>\"'`".contains(&b))
                .count();
            // `token = useToken1()` or `key = row1[0]` is code, not a value.
            if matches!(bytes.get(i + len), Some(b'(' | b'[')) {
                return false;
            }
            // `MY_TOKEN: Type1 = ...` or `fn f(token: Token1)` is a type annotation.
            if colon
                && matches!(
                    bytes.get(skip_blanks(i + len)),
                    Some(b'=' | b';' | b',' | b')')
                )
            {
                return false;
            }
            let value = &bytes[i..i + len];
            // `token = user1.token` or `token: crate::Win32::Handle`: a path in code.
            if contains(value, b"::")
                || (value.contains(&b'.') && value.iter().all(|&b| is_word(b) || b == b'.'))
            {
                return false;
            }
            value
        }
    };
    looks_like_a_secret(value)
}

fn looks_like_a_secret(value: &[u8]) -> bool {
    if !(KV_MIN_VALUE..=KV_MAX_VALUE).contains(&value.len())
        || value.iter().any(|b| b.is_ascii_whitespace())
        || !value.iter().any(u8::is_ascii_alphabetic)
        || !value.iter().any(u8::is_ascii_digit)
        || matches!(value[0], b'$' | b'%' | b'{' | b'<' | b'[' | b'*')
    {
        return false;
    }
    let lower: Vec<u8> = value.iter().map(u8::to_ascii_lowercase).collect();
    !KV_PLACEHOLDER_WORDS
        .iter()
        .any(|word| contains(&lower, word))
}
