# Security policy

Please do not post OAuth tokens, Codex `auth.json` contents, cookies, or usage
snapshots in a public issue.

For a suspected security issue, use a private GitHub Security Advisory for this
repository. Include the affected version, macOS version, and a minimal
reproduction without credentials.

GPT Usage stores credentials in the local macOS Keychain and does not include
those credentials in logs, the source tree, or the DMG build output.
