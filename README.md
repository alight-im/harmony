# Harmony

Harmony is an AI assistant and agent harness, in Swift 6.4 end to end: a
server that holds every conversation, and SwiftUI apps for iPhone and Mac
that keep a replica of it in sync.

| Folder | What it is |
| --- | --- |
| `Core/` | Shared by the server and the apps: the data model and its functions (`HarmonyCore`), the agent harness, and the apps' data layer (`HarmonyClient`) |
| `Server/` | `harmonyd`: the database of record (KwiftDB, replicated across instances), sync to the apps over QUIC, the reply worker, Alight Account sign-in (Clerk until it is switched off), Hummingbird for HTTP. `Server/Dockerfile` builds its container image |
| `App/` | The SwiftUI app for iOS and macOS, and the `harmony-tunnel` launch agent that runs Work tools on a Mac |
| `Tools/` | `harmony-server`, which builds, deploys and runs everything |
| `Plugins/` | Plugin apps: logic compiled to WebAssembly, drawn with native components |
| `docs/` | The specs. `DATA.md` is the data model, functions, worker, sign-in and server setup |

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
  user's Mac through the tunnel, as that user.

## Build and run

Everything builds with SwiftPM; there is no Xcode project. The `harmony`
CLI (`Tools`, docs/CLI.md) manages it all:

```sh
harmony build [server|mac|catalyst|ios]   # rebuild without restarting
harmony install [mac|catalyst|ios]        # rebuild and install the apps here
harmony server deploy                     # build harmonyd, install it on the box, roll back if unhealthy
harmony server status | logs | env        # the box's harmonyd
harmony app publish <App>.hsr [--built-in] [--section popular|new]   # one section
```

Harmony's own Apps (HSR, Swift Tools, Cargo Tools, Cairn, Aven) build with
`Plugins/Kit/scripts/build-harmony-apps.sh <version>`; the app carries none,
every device downloads the enabled ones from the server. Paper, the pages
editor (docs/PAPER.md), is not an App: it is native in the Harmony app.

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

The version is the `version` constant in every `Package.swift`. When it names
the current release week and `RELEASE.md` has its heading, the weekly release
builds the image and publishes the release. Harmony is developed in the
Tessera monorepo and mirrored here by Cairn.
