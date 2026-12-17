# Security policy

## Reporting a vulnerability

Please **do not open a public issue** for security problems. Use GitHub's private reporting instead: **Security → Report a vulnerability** on this repository.

Include what you found, the steps to reproduce it, and the macOS and app versions. You can expect an acknowledgement within a few days.

## Scope and design notes

- Credentials (Bearer tokens, API keys, session cookies) are stored only in the macOS Keychain, never in `UserDefaults`, logs or the local ledger.
- The only network destinations are the endpoints you configure on a profile (a Daily Log API base URL, or a webhook URL and optional read URL). Local files profiles make no network requests. The webhook destination refuses cross-origin redirects so credentials and custom headers are never forwarded to another host.
- Other tools' session stores (T3 Code, Claude Code, OpenCode, Antigravity) are opened read-only.
- Local file output never overwrites or deletes a file Daily Log did not create.

Reports about any of these guarantees being violated are especially welcome.
