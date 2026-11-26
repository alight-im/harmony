# 26.11.2

**Project:** Harmony  
**Release week:** 2026-11-09 – 2026-11-15

## Highlights

- Harmony's Swift rewrite moved into the Tessera monorepo: Core, Server, App, Tools and Plugins, with `docs/DATA.md` as the spec.
- The tunnel: Work conversations can run shell commands and file operations on a paired Mac, as the user, through the `harmony-tunnel` launch agent.

## Added

- Tunnel data model: `tunnel_devices` and `tunnel_calls`, their mutations and queries, and the tools `command`, `read_file`, `write_file`, `list_directory` and `delete_file`.
- Server: tunnel device sign-in, the worker's tunnel tools (offline and timeout answers, cancellation on stop) and hourly pruning of ended calls.
- Mac app: the `harmony-tunnel` launch agent, registered with `SMAppService` after the user approves it; tunnel settings, the device list and the Work device picker.
- Per-account model logins: each account links its own Claude and OpenAI subscriptions, several per provider, with rotation on limits and an option to keep a conversation on one login.
- Server: memory, web tools through Parallel and file uploads.
- CI for every Swift package on macOS 27, the iOS 27 simulator and Linux, and a weekly release that builds the server's container image, `ghcr.io/tessera-os/harmony-server`.

## Changed

- `harmony-server` bundles the tunnel agent and its launch agent plist in the Mac app and installs it to `~/Applications`.
- Models need the account's own login; the server's Claude login was imported into its owner's account.

## Validation

- Filtered tests: `TunnelDataTests` (Core) and `AppBundleTests.bundlesHelpersAndLaunchAgents` (Tools) pass.
- The server was deployed to the production box; the Mac app was built, signed (`codesign --verify --deep --strict`) and installed with `harmony-tunnel` and its launch agent.
- The new CI and container workflows had not run yet when these notes were written.

## Known limitations

- Memory jobs fail for an account without an OpenAI login linked.
- The C++ in `Core/src` and `gateway/` is kept for reference and is not built.
