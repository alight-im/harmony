# Harmony

Harmony is an AI assistant and agent harness, in Swift 6.4 end to end: a
server that holds every conversation, and SwiftUI apps for iPhone and Mac
that keep a replica of it in sync.

| Folder | What it is |
| --- | --- |
| `Core/` | Shared by the server and the apps: the data model and its functions (`HarmonyCore`), the agent harness, and the apps' data layer (`HarmonyClient`) |
| `Server/` | `harmonyd`: the database of record (KwiftDB, replicated across instances), sync to the apps over QUIC, the reply worker, Alight Account sign-in, Hummingbird for HTTP. `Server/Dockerfile` builds its container image |
| `App/` | The SwiftUI app for iOS and macOS |
| `Tunnel/` | Harmony Tunnel: the agent that runs Work tools on a person's computer, and its `harmony-tunnel` executable, with no UI, for macOS, Linux and Windows. The Mac app embeds it; `harmony tunnel install` runs it standalone |
| `Tools/` | `harmony`, the command line that builds, installs and drives everything |
| `Plugins/` | Plugin apps: logic compiled to WebAssembly, drawn with native components |

The specs are in the monorepo's documentation site (`docs/apps/Sources/HarmonyDocumentation/`): Harmony data covers the data model, functions, worker, sign-in and server setup.

Apps and server talk only through KwiftDB sync over QUIC bidirectional
streams: no WebSocket, no HTTP API for app data, and no JSON except at the
model providers. `Core/src` and `gateway/` hold the earlier C++ core, kept for
reference only.

## What it does

- Chat and Work conversations, with projects, a library, memory and images.
- Models through the account's own Claude and OpenAI subscription logins,
  several per provider, rotated when one reaches its limit.
- Web tools, file uploads and memory on the server.
- Work runs an agent with real tools on a chosen target: the cloud, or the
  user's computer through the tunnel, as that user.

## Build and run

Everything builds with SwiftPM; there is no Xcode project. Alight Build
(`../../swift-packages/alight-build`) builds and installs the apps and
harmonyd; the `harmony` CLI (`Tools`; its spec is Harmony CLI, daemon and
HSRHarmony) manages the rest:

```sh
alight build harmony --platform ios --ipa   # the unsigned IPA in iCloud Drive
alight install harmony --platform mac       # build and install the Mac app (or catalyst)
alight install harmony --platform server    # build harmonyd and restart the local one
harmony local status | logs | env           # a harmonyd on this computer, for testing
harmony server secrets list               # production harmonyd's keys in ACS Secrets
```

Build `hsr-package` from `Plugins/HSR`, then run
`hsr-package build-apps Plugins/Kit [App folder names ...]` from this folder.
Without names it packages the noninternal Apps. Set `HARMONY_WASM_SCRATCH`
outside the checkout or use the temporary directory printed at startup.
Devices download enabled Apps from the server. Paper, the pages editor,
is built into Harmony.

The server builds in release, the apps in debug. Run only the tests a change
touches, `swift test --filter <Test>` in the package; CI runs every suite on
macOS 27, the iOS 27 simulator and Linux.

## Server image

Each weekly release pushes `ghcr.io/tessera-os/harmony-server`. Build it from
the monorepo root, since the server depends on `swift-packages/` by path:

```sh
docker build -f apps/harmony-swift/Server/Dockerfile -t harmony-server .
```

It listens for sync on UDP 4433 and HTTP on TCP 3000, and keeps its data in
`/var/lib/harmony`; the rest of its settings come from the environment
(`Server/Sources/HarmonyServer/ServerConfiguration.swift`).

## Releases

The version is the `version` constant in every `Package.swift`: the release's
date, `year.month.day` without leading zeros. SwiftPM tags take only three
numbers, so a second release waits for the next day. When the version is a date
in the current release week and `RELEASE.md` has its heading, the weekly release
builds the image and publishes the release. Harmony is developed in the
Tessera monorepo and mirrored here by Cairn.
