//! Table-driven tests for the F1 detector.
//!
//! Every token here is fake. Most are assembled with `concat!` so the source
//! never holds a contiguous token-shaped string that secret scanners (GitHub
//! push protection, gitleaks) would flag. The AWS key is AWS's documented
//! example and the JWT is the jwt.io sample.

use std::time::{Duration, Instant};

use dwindle_core::{MAX_SCAN_BYTES, Pattern, detect};

// 36 characters.
const GH_BODY: &str = "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0";
// 22 + "_" + 59 = 82 characters.
const GH_PAT_BODY: &str = concat!(
    "11EXAMPLE0000000000000",
    "_",
    "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEabc"
);

const GITHUB_PAT_CLASSIC: &str = concat!("gh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0");
const GITHUB_FINE_GRAINED: &str = concat!(
    "github",
    "_pat_",
    "11EXAMPLE0000000000000_EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEabc"
);
// Split so the whole string never appears in source; secret scanners flag it.
const AWS_EXAMPLE_KEY_ID: &str = concat!("AK", "IA", "IOSFODNN7EXAMPLE");
const SLACK_BOT: &str = concat!(
    "xo",
    "xb-",
    "0000000000-0000000000-EXAMPLEEXAMPLEEXAMPLE000"
);
const STRIPE_LIVE: &str = concat!("sk", "_live_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLE");
const ANTHROPIC: &str = concat!(
    "sk-",
    "ant-",
    "api03-",
    "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE-_xyAA"
);
const OPENAI_PROJECT: &str = concat!(
    "sk-",
    "proj-",
    "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"
);
const JWT_IO_SAMPLE: &str = concat!(
    "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9",
    ".",
    "eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ",
    ".",
    "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
);
// 70 base64 characters across two lines.
const PEM_BODY: &str = "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n";

/// (case label, text, expected pattern)
const POSITIVE: &[(&str, &str, Pattern)] = &[
    // GitHub
    ("github ghp_", GITHUB_PAT_CLASSIC, Pattern::GitHubToken),
    (
        "github gho_",
        concat!("gh", "o_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
        Pattern::GitHubToken,
    ),
    (
        "github ghs_",
        concat!("gh", "s_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
        Pattern::GitHubToken,
    ),
    (
        "github ghu_",
        concat!("gh", "u_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
        Pattern::GitHubToken,
    ),
    (
        "github ghr_",
        concat!("gh", "r_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
        Pattern::GitHubToken,
    ),
    (
        "github token in export line",
        concat!(
            "export GITHUB_TOKEN=",
            "gh",
            "p_",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"
        ),
        Pattern::GitHubToken,
    ),
    (
        "github fine-grained pat",
        GITHUB_FINE_GRAINED,
        Pattern::GitHubFineGrainedPat,
    ),
    (
        "github fine-grained pat in quotes",
        concat!(
            "token = \"",
            "github",
            "_pat_",
            "11EXAMPLE0000000000000_EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEabc",
            "\""
        ),
        Pattern::GitHubFineGrainedPat,
    ),
    // AWS
    (
        "aws documented example",
        AWS_EXAMPLE_KEY_ID,
        Pattern::AwsAccessKeyId,
    ),
    (
        "aws temporary key id",
        concat!("AS", "IA", "IOSFODNN7EXAMPLE"),
        Pattern::AwsAccessKeyId,
    ),
    (
        "aws in credentials file",
        concat!(
            "[default]\naws_access_key_id = ",
            "AK",
            "IA",
            "IOSFODNN7EXAMPLE",
            "\nregion = us-east-1\n"
        ),
        Pattern::AwsAccessKeyId,
    ),
    // Slack
    ("slack bot", SLACK_BOT, Pattern::SlackToken),
    (
        "slack user",
        concat!(
            "xo",
            "xp-",
            "0000000000-0000000000-0000000000-EXAMPLEEXAMPLEEXAMPLEEXAMPLE0000"
        ),
        Pattern::SlackToken,
    ),
    (
        "slack app-level",
        concat!(
            "xa",
            "pp-",
            "1-A0EXAMPLE00-0000000000000-EXAMPLEEXAMPLEEXAMPLE"
        ),
        Pattern::SlackToken,
    ),
    // Stripe
    ("stripe secret live", STRIPE_LIVE, Pattern::StripeLiveKey),
    (
        "stripe restricted live",
        concat!("rk", "_live_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
        Pattern::StripeLiveKey,
    ),
    (
        "stripe in json",
        concat!(
            "{\"key\":\"",
            "sk",
            "_live_",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLE",
            "\"}"
        ),
        Pattern::StripeLiveKey,
    ),
    // Anthropic
    ("anthropic api key", ANTHROPIC, Pattern::AnthropicApiKey),
    (
        "anthropic admin key",
        concat!(
            "sk-",
            "ant-",
            "admin01-",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"
        ),
        Pattern::AnthropicApiKey,
    ),
    (
        "anthropic in env line",
        concat!(
            "ANTHROPIC_API_KEY=",
            "sk-",
            "ant-",
            "api03-",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"
        ),
        Pattern::AnthropicApiKey,
    ),
    // OpenAI
    ("openai project key", OPENAI_PROJECT, Pattern::OpenAiApiKey),
    (
        "openai service account key",
        concat!(
            "sk-",
            "svcacct-",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"
        ),
        Pattern::OpenAiApiKey,
    ),
    (
        "openai legacy 48 alnum with marker",
        concat!(
            "sk-",
            "EXAMPLEEXAMPLEEXAMPL",
            "T3Blbk",
            "FJ",
            "EXAMPLEEXAMPLEEXAMPL"
        ),
        Pattern::OpenAiApiKey,
    ),
    // JWT
    ("jwt.io sample", JWT_IO_SAMPLE, Pattern::Jwt),
    (
        "jwt in bearer header",
        concat!(
            "Authorization: Bearer ",
            "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9",
            ".",
            "eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6IkpvaG4gRG9lIiwiaWF0IjoxNTE2MjM5MDIyfQ",
            ".",
            "SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"
        ),
        Pattern::Jwt,
    ),
    // PEM
    (
        "pem rsa",
        concat!(
            "-----BEGIN RSA ",
            "PRIVATE KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END RSA PRIVATE KEY-----\n"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pem pkcs8",
        concat!(
            "-----BEGIN ",
            "PRIVATE KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END PRIVATE KEY-----"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pem openssh",
        concat!(
            "-----BEGIN OPENSSH ",
            "PRIVATE KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END OPENSSH PRIVATE KEY-----"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pem ec without end line (partial copy)",
        concat!(
            "-----BEGIN EC ",
            "PRIVATE KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pem encrypted pkcs8",
        concat!(
            "-----BEGIN ENCRYPTED ",
            "PRIVATE KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END ENCRYPTED PRIVATE KEY-----"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pem legacy encrypted rsa with headers",
        concat!(
            "-----BEGIN RSA ",
            "PRIVATE KEY-----\n",
            "Proc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,00000000000000000000000000000000\n\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END RSA PRIVATE KEY-----"
        ),
        Pattern::PemPrivateKey,
    ),
    (
        "pgp private key block",
        concat!(
            "-----BEGIN PGP ",
            "PRIVATE KEY BLOCK-----\n\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END PGP PRIVATE KEY BLOCK-----"
        ),
        Pattern::PemPrivateKey,
    ),
    // Google
    (
        "google api key",
        concat!("AI", "za", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
        Pattern::GoogleApiKey,
    ),
    (
        "google api key with - and _",
        concat!("AI", "za", "Sy-EXAMPLE_EXAMPLEEXAMPLEEXAMPLE012"),
        Pattern::GoogleApiKey,
    ),
    (
        "google api key in a url",
        concat!(
            "https://maps.example.com/api/js?key=",
            "AI",
            "za",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE",
            "&callback=init"
        ),
        Pattern::GoogleApiKey,
    ),
    // Discord: first segment is base64 of a made-up user id
    (
        "discord bot token, 18-digit id",
        concat!(
            "MTAwMDAwMDAwMDAwMDAwMDAx",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
        Pattern::DiscordBotToken,
    ),
    (
        "discord bot token, 17-digit id",
        concat!(
            "MTAwMDAwMDAwMDAwMDAwMDA",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
        Pattern::DiscordBotToken,
    ),
    (
        "discord bot token, 20-digit id and 38-char hmac",
        concat!(
            "OTk5OTk5OTk5OTk5OTk5OTk5OTk",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXA"
        ),
        Pattern::DiscordBotToken,
    ),
    (
        "discord bot token in an auth header",
        concat!(
            "Authorization: Bot ",
            "MTAwMDAwMDAwMDAwMDAwMDAx",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
        Pattern::DiscordBotToken,
    ),
    // Generic KEY=value fallback (made-up values)
    (
        "env file line",
        "DB_PASSWORD=n0tR3alPassw0rd",
        Pattern::KeyValueSecret,
    ),
    (
        "export with quotes",
        "export API_TOKEN=\"n0t-a-real-t0ken-9f8e7d\"",
        Pattern::KeyValueSecret,
    ),
    (
        "json client secret",
        "{\"client_id\": \"app\", \"client_secret\": \"n0tRealS3cret42\"}",
        Pattern::KeyValueSecret,
    ),
    (
        "yaml password",
        "database:\n  user: app\n  password: n0tR3al-yaml-9\n",
        Pattern::KeyValueSecret,
    ),
    (
        "python api key",
        "OPENAI_API_KEY = 'n0tR3alKeyValue77'",
        Pattern::KeyValueSecret,
    ),
    (
        "access token in a query string",
        "https://api.test/v1/items?access_token=n0tR3al7oken99&page=2",
        Pattern::KeyValueSecret,
    ),
    (
        "aws secret access key in env form",
        "AWS_SECRET_ACCESS_KEY=n0tReal/AwsSecretKey+9q8w7e6r5t4y3u2i1o0p",
        Pattern::KeyValueSecret,
    ),
    (
        "php array",
        "'password' => 'n0tR3alPhp9'",
        Pattern::KeyValueSecret,
    ),
    (
        "go short assignment",
        "token := \"n0tR3alGo7oken\"",
        Pattern::KeyValueSecret,
    ),
    (
        "http header",
        "api-key: n0tR3al-header-1",
        Pattern::KeyValueSecret,
    ),
    (
        "sql server connection string",
        "Server=db;User Id=app;Password=n0tR3alSql9;",
        Pattern::KeyValueSecret,
    ),
    (
        "private key setting",
        "SIGNING_PRIVATE_KEY=n0tR3alPr1vateK3y",
        Pattern::KeyValueSecret,
    ),
    // Database URLs
    (
        "postgres url",
        "postgres://app:EXAMPLEpassword@db.example.com:5432/app",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "postgresql with driver",
        "postgresql+psycopg2://app:EXAMPLE@localhost/app",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "mysql url",
        "mysql://root:EXAMPLE@127.0.0.1:3306/shop",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "mongodb+srv url",
        "mongodb+srv://user:EXAMPLE@cluster0.example.net/?retryWrites=true",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "redis password only",
        "redis://:EXAMPLE@cache.example.com:6379/0",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "jdbc mysql url",
        "jdbc:mysql://app:EXAMPLE@db.example.com/app",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "uppercase scheme",
        "POSTGRES://app:EXAMPLE@db.example.com/app",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "database url in env line",
        "DATABASE_URL=postgres://app:EXAMPLE@db/app",
        Pattern::DatabaseUrlWithPassword,
    ),
    (
        "password with @ in it",
        "postgres://app:EX@MPLE@db.example.com/app",
        Pattern::DatabaseUrlWithPassword,
    ),
];

/// (case label, text) pairs that must not be flagged.
const NEGATIVE: &[(&str, &str)] = &[
    // Things that look random but are not secrets
    ("empty", ""),
    ("whitespace", "   \n\t  "),
    ("uuid v4 lowercase", "f47ac10b-58cc-4372-a567-0e02b2c3d479"),
    ("uuid uppercase", "123E4567-E89B-12D3-A456-426614174000"),
    (
        "uuid in sentence",
        "Request id 9b2c6a1e-3f4d-4e5a-8b7c-1d2e3f4a5b6c failed, retrying.",
    ),
    ("git sha", "e83c5163316f89bfbde7d9ab23ca2e25604af290"),
    ("short git sha", "e83c516"),
    (
        "git log line",
        "commit 3f786850e387550fdab836ed7e6dc881de23001b (HEAD -> main)",
    ),
    ("md5 hex", "d41d8cd98f00b204e9800998ecf8427e"),
    (
        "sha256 hex",
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    ),
    (
        "sha512 hex",
        "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e",
    ),
    (
        "sri hash",
        "sha384-oqVuAfXRKap7fdgcCY5uykM6+R9GqQ8K/uxy9rx7HNQlGYl1kPzQho1wx4JwY8wC",
    ),
    (
        "base64 text",
        "SGVsbG8sIHdvcmxkISBUaGlzIGlzIGp1c3QgYSBub3JtYWwgc2VudGVuY2Uu",
    ),
    // Ordinary prose and code
    ("sentence", "Please review the pull request before lunch."),
    (
        "sentence with numbers",
        "We shipped 3 releases in 2026 and closed 128 issues.",
    ),
    (
        "prose mentioning ghp_",
        "Classic GitHub tokens start with ghp_ and are 40 characters long.",
    ),
    (
        "prose mentioning AKIA",
        "Long-term AWS access key IDs begin with AKIA.",
    ),
    (
        "prose mentioning sk-",
        "Keys that start with sk- should never be committed.",
    ),
    (
        "prose mentioning xoxb",
        "Slack bot tokens look like xoxb- followed by numbers.",
    ),
    (
        "prose mentioning pem",
        "Paste the block that starts with -----BEGIN PRIVATE KEY----- into the form.",
    ),
    (
        "rust snippet",
        "fn main() { let key = std::env::var(\"API_KEY\").unwrap(); println!(\"{key}\"); }",
    ),
    (
        "plain https url",
        "https://github.com/rust-lang/rust/commit/e83c5163316f89bfbde7d9ab23ca2e25604af290",
    ),
    ("email address", "someone@example.com"),
    (
        "file path",
        "/Users/example/Library/Application Support/dwindle/config.toml",
    ),
    ("version string", "v1.2.3-rc.4+build.5"),
    // Near misses: GitHub
    (
        "ghp_ body too short",
        concat!("gh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
    ),
    (
        "ghp_ body too long",
        concat!("gh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE000"),
    ),
    (
        "ghp_ glued to a word",
        concat!("xgh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
    ),
    (
        "ghp_ glued to a hyphen",
        concat!("build-gh", "p_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
    ),
    (
        "github_pat_ too short",
        concat!("github", "_pat_", "11EXAMPLE0000000000000_EXAMPLE"),
    ),
    // Near misses: AWS
    ("aws id too short", concat!("AK", "IA", "IOSFODNN7EXAMPL")),
    ("aws id too long", concat!("AK", "IA", "IOSFODNN7EXAMPLE1")),
    (
        "aws id with non-base32 digit",
        concat!("AK", "IA", "IOSFODNN1EXAMPLE"),
    ),
    ("aws id lowercase", "akiaiosfodnn7example"),
    ("unrelated AKIA word", "AKIAPRODUCTION"),
    // Near misses: Slack
    (
        "slack prefix with words",
        concat!("xo", "xb-", "not-a-real-token-at-all"),
    ),
    ("slack prefix too short", concat!("xo", "xb-", "12345-6789")),
    // Near misses: Stripe
    (
        "stripe test key",
        concat!("sk", "_test_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
    ),
    (
        "stripe publishable live key",
        concat!("pk", "_live_", "EXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
    ),
    ("stripe live too short", concat!("sk", "_live_", "EXAMPLE")),
    // Near misses: Anthropic / OpenAI
    (
        "anthropic too short",
        concat!("sk-", "ant-", "api03-", "EXAMPLE"),
    ),
    (
        "openai project too short",
        concat!("sk-", "proj-", "EXAMPLE"),
    ),
    ("sk- with short body", "sk-EXAMPLE12345"),
    ("sk- kebab case identifier", "sk-learn-compat-shim"),
    // Near misses: JWT
    ("jwt header only", "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9"),
    (
        "jwt without signature",
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0",
    ),
    ("dotted triple not a jwt", "abc.def.ghi"),
    // Near misses: PEM
    (
        "pem public key",
        concat!(
            "-----BEGIN PUBLIC KEY-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END PUBLIC KEY-----"
        ),
    ),
    (
        "pem certificate",
        concat!(
            "-----BEGIN CERTIFICATE-----\n",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\nEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE\n",
            "-----END CERTIFICATE-----"
        ),
    ),
    (
        "pem private header with no body",
        concat!(
            "-----BEGIN RSA ",
            "PRIVATE KEY-----\n-----END RSA PRIVATE KEY-----"
        ),
    ),
    // Near misses: Google
    (
        "google key too short",
        concat!("AI", "za", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPL"),
    ),
    (
        "google key too long",
        concat!("AI", "za", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE0"),
    ),
    (
        "google prefix lowercase",
        concat!("ai", "za", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
    ),
    (
        "google prefix glued to a word",
        concat!("xAI", "za", "EXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLE"),
    ),
    (
        "prose mentioning AIza",
        "Google API keys start with AIza and are 39 characters.",
    ),
    // Near misses: Discord
    (
        "discord id segment is not digits",
        concat!(
            "MUVYQU1QTEVFWEFNUExFRVhB",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
    ),
    (
        "discord id has a non-digit at the end",
        concat!(
            "MTIzNDU2Nzg5MDEyMzQ1Nlg4",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
    ),
    (
        "discord id with leading zero",
        concat!(
            "MDEwMDAwMDAwMDAwMDAwMDAwMQ",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
    ),
    (
        "discord id only 16 digits",
        concat!(
            "MTAwMDAwMDAwMDAwMDAwMA",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
    ),
    (
        "discord timestamp too short",
        concat!(
            "MTAwMDAwMDAwMDAwMDAwMDAx",
            ".",
            "EXAMP",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMPL"
        ),
    ),
    (
        "discord hmac too short",
        concat!(
            "MTAwMDAwMDAwMDAwMDAwMDAx",
            ".",
            "EXAMPL",
            ".",
            "EXAMPLEEXAMPLEEXAMPLEEXAMP"
        ),
    ),
    ("discord id alone", "MTAwMDAwMDAwMDAwMDAwMDAx"),
    (
        "dotted file name",
        "Meeting-notes-2026-12-14.final.draft-v2",
    ),
    // Near misses: KEY=value
    ("max_tokens setting", "max_tokens=4096"),
    ("empty value", "DB_PASSWORD="),
    ("env var reference", "PASSWORD=${DB_PASSWORD}"),
    (
        "github actions secret reference",
        "token: ${{ secrets.GITHUB_TOKEN }}",
    ),
    ("your_ placeholder", "api_key = \"YOUR_API_KEY_HERE1\""),
    ("changeme placeholder", "password: changeme123"),
    ("masked value", "password = \"********\""),
    ("redacted value", "access_token=redacted123"),
    ("angle bracket placeholder", "secret = <your-secret-1>"),
    (
        "os.environ lookup",
        "SECRET_KEY = os.environ[\"SECRET_KEY\"]",
    ),
    ("function call", "const token = useToken1()"),
    ("dotted variable", "token = user1.token"),
    ("comparison", "if password == \"hunter22x\":"),
    ("value too short", "password: short1"),
    (
        "prose after a colon",
        "Token: the one from your account settings page 2",
    ),
    ("quoted value with spaces", "password: \"x x x x 1 2 3 4\""),
    (
        "key ends in hash",
        "password_hash=9f86d081884c7d659a2feaa0c55ad015",
    ),
    ("key ends in field", "passwordField: TextField1"),
    ("tokenizer name", "tokenizer: cl100k_base"),
    ("letters only", "password: correcthorsebattery"),
    ("digits only", "pin_token=12345678"),
    (
        "prose about passwords",
        "Reset your password: go to Settings, then Account 2.",
    ),
    ("css token variable", "--token-color: #1f2937;"),
    (
        "rust const type",
        "pub const IFLA_INET6_TOKEN: _bindgen_ty_5 = _bindgen_ty_5::IFLA_INET6_TOKEN;",
    ),
    (
        "static type",
        "pub static CSSMOID_UserPassword: SecAsn1Oid;",
    ),
    (
        "typed parameter",
        "fn sign(token: Token256, now: u64) -> bool",
    ),
    (
        "rust path type",
        "fn f(clienttoken : super::super::Win32::Foundation:: HANDLE)",
    ),
    // Near misses: database URLs
    (
        "db url without password",
        "postgres://app@db.example.com:5432/app",
    ),
    (
        "db url with port only",
        "postgres://db.example.com:5432/app",
    ),
    (
        "db url with empty password",
        "postgres://app:@db.example.com/app",
    ),
    (
        "db url with env placeholder",
        "postgres://app:${DB_PASSWORD}@db.example.com/app",
    ),
    (
        "db url with template placeholder",
        "postgres://app:{{password}}@db.example.com/app",
    ),
    (
        "db url with angle placeholder",
        "postgres://app:<password>@db.example.com/app",
    ),
    (
        "db url with masked password",
        "postgres://app:****@db.example.com/app",
    ),
    (
        "http url with credentials",
        "https://user:EXAMPLE@example.com/path",
    ),
    (
        "db scheme in prose",
        "Connect with postgres:// and your usual user.",
    ),
];

#[test]
fn positive_cases_match_expected_pattern() {
    for &(label, text, expected) in POSITIVE {
        let got = detect(text).map(|f| f.pattern);
        assert_eq!(got, Some(expected), "case `{label}`");
    }
}

#[test]
fn negative_cases_do_not_match() {
    for &(label, text) in NEGATIVE {
        let got = detect(text).map(|f| f.pattern);
        assert_eq!(got, None, "case `{label}`");
    }
}

#[test]
fn every_pattern_has_a_positive_case() {
    for pattern in Pattern::ALL {
        assert!(
            POSITIVE.iter().any(|&(_, _, p)| p == pattern),
            "no positive case for {pattern}"
        );
    }
}

#[test]
fn pattern_names_are_unique_snake_case() {
    let mut names: Vec<&str> = Pattern::ALL.iter().map(|p| p.name()).collect();
    for name in &names {
        assert!(
            name.bytes().all(|b| b.is_ascii_lowercase() || b == b'_'),
            "{name}"
        );
    }
    names.sort_unstable();
    names.dedup();
    assert_eq!(names.len(), Pattern::ALL.len());
}

#[test]
fn finding_never_contains_the_scanned_text() {
    for &(label, text, _) in POSITIVE {
        let finding = detect(text).expect(label);
        let debug = format!("{finding:?}");
        let display = finding.pattern.to_string();
        for rendered in [debug.as_str(), display.as_str(), finding.pattern_name()] {
            assert!(
                !rendered.contains("EXAMPLE"),
                "case `{label}` leaks text: {rendered}"
            );
        }
    }
}

#[test]
fn anthropic_keys_are_not_reported_as_openai() {
    assert_eq!(
        detect(ANTHROPIC).map(|f| f.pattern),
        Some(Pattern::AnthropicApiKey)
    );
}

#[test]
fn finds_a_secret_buried_in_a_larger_copy() {
    let text = format!(
        "Notes from the incident call.\n\n{}\n\nRotate this today.\n",
        SLACK_BOT
    );
    assert_eq!(detect(&text).map(|f| f.pattern), Some(Pattern::SlackToken));
}

#[test]
fn text_at_the_size_limit_is_scanned() {
    let mut text = " ".repeat(MAX_SCAN_BYTES - STRIPE_LIVE.len());
    text.push_str(STRIPE_LIVE);
    assert_eq!(text.len(), MAX_SCAN_BYTES);
    assert_eq!(
        detect(&text).map(|f| f.pattern),
        Some(Pattern::StripeLiveKey)
    );
}

#[test]
fn text_over_the_size_limit_is_skipped() {
    let mut text = " ".repeat(MAX_SCAN_BYTES + 1 - STRIPE_LIVE.len());
    text.push_str(STRIPE_LIVE);
    assert_eq!(text.len(), MAX_SCAN_BYTES + 1);
    assert_eq!(detect(&text), None);
}

#[test]
fn non_ascii_text_around_a_token() {
    let text = format!("clé secrète → {GITHUB_PAT_CLASSIC} ✅");
    assert_eq!(detect(&text).map(|f| f.pattern), Some(Pattern::GitHubToken));
    assert_eq!(detect("naïve café résumé — 日本語のテキスト"), None);
}

#[test]
fn constant_bodies_have_the_lengths_the_rules_expect() {
    assert_eq!(GH_BODY.len(), 36);
    assert_eq!(GH_PAT_BODY.len(), 82);
    assert!(GITHUB_FINE_GRAINED.ends_with(GH_PAT_BODY));
    assert!(GITHUB_PAT_CLASSIC.ends_with(GH_BODY));
    assert_eq!(
        PEM_BODY.bytes().filter(u8::is_ascii_alphanumeric).count(),
        70
    );
    assert_eq!(AWS_EXAMPLE_KEY_ID.len(), 20);
    assert_eq!(OPENAI_PROJECT.len() - "sk-proj-".len(), 49);
    assert_eq!(JWT_IO_SAMPLE.split('.').count(), 3);
}

/// Worst-case inputs packed with prefixes must still scan in linear time.
/// The PRD budget is 50 ms for 64 KB. The bound here is loose because CI also runs
/// this as a debug build under Rosetta; a quadratic scan still takes far longer.
#[test]
fn adversarial_inputs_at_the_size_limit_stay_fast() {
    let fillers = [
        "eyJ.",
        "sk-",
        " ghp_",
        " AKIA",
        " xoxb-1-",
        "a://",
        "postgres://a:b",
        "-----BEGIN PRIVATE KEY-----",
        "-----BEGIN ",
        " AIza",
        "MTAwMDAwMDAwMDAwMDAwMDAx.",
        " MTAwMDAwMDAwMDAwMDAwMDAx.EXAMPL.",
        "token=",
        "a_token: \"",
        " password ",
    ];
    for filler in fillers {
        let text: String = filler.repeat(MAX_SCAN_BYTES / filler.len());
        let start = Instant::now();
        let _ = detect(&text);
        let elapsed = start.elapsed();
        assert!(
            elapsed < Duration::from_secs(2),
            "filler {filler:?} took {elapsed:?}"
        );
    }
}
