# Security policy

Please do not post OAuth tokens, Codex `auth.json` contents, cookies, or usage
snapshots in a public issue.

For a suspected security issue, use a private GitHub Security Advisory for this
repository. Include the affected version, macOS version, and a minimal
reproduction without credentials.

GPT Usage stores credentials in the local macOS Keychain and does not include
those credentials in logs, the source tree, or the DMG build output.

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
