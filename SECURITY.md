# Security policy

Please do not post OAuth tokens, Codex `auth.json` contents, cookies, or usage
snapshots in a public issue.

For a suspected security issue, use a private GitHub Security Advisory for this
repository. Include the affected version, macOS version, and a minimal
reproduction without credentials.

GPT Usage stores credentials in the local macOS Keychain and does not include
those credentials in logs, the source tree, or the DMG build output.

## Account data

Browser sign-in uses a temporary loopback listener, an attempt-specific state,
and PKCE. The listener accepts only the expected local host, port and callback
path. It stops on completion, cancellation or timeout. Do not share callback
URLs, including in screenshots or diagnostics.

GPT Usage stores its own OAuth credentials in the macOS Keychain. Requests for
account data use an ephemeral session with redirects, cookies and persistent
caches disabled. The app reads the local Codex login file without writing it
or rotating its refresh token. Removing an account deletes the corresponding
app credential and hides a linked local Codex account from automatic import.
The operation leaves Codex files and upstream sessions unchanged.

Local preferences may contain email addresses, account identifiers, usage
history, notification thresholds and the last observed quota window. Daily
Codex session summaries are cached in memory. Notifications are opt-in and
omit account names by default.

## In-app updates

Starting with 1.2, GPT Usage checks the public stable release of
`anyran/GPTUsage` using an isolated HTTPS session without account credentials.
Installation requires a user action. The updater checks GitHub's SHA-256
digests for both assets, the checksum file, bundle identity, version,
compatibility, and macOS code signature before swapping the application.
When the installed app has a signing team, the replacement must also satisfy
its designated signing requirement.

Current releases use ad-hoc signing and have no Apple notarization. Both
digests and assets are controlled by the same release repository. A valid
ad-hoc signature checks bundle integrity but does not authenticate the
publisher independently of GitHub. Treat control of the release workflow
and repository as part of the update trust boundary.
