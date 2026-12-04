## Keep AGENTS.md current

A change that makes an AGENTS.md wrong or incomplete updates it in the same change. That means this file, Harmony's (`apps/harmony-swift/AGENTS.md`) or Kios's (`kios/AGENTS.md`), whichever covers the code: a new rule, command, layout, workflow or convention, or one that no longer holds. Rewrite or remove what became wrong rather than adding a note beside it.

Only durable, relevant rules and facts belong here. Don't stuff it with session notes, progress logs, to-do lists, findings or anything already said elsewhere. Never write anything tied to one machine or its current state: no local paths, user names, mount points, hostnames of a personal machine, installed versions, free disk space or what happens to be running.

DO NOT create any "smoke test", "probe" and anything that isn't meant to either: showcase the iOS UI or be driven by a real human. Anything called "smoke" or "probe" is outright **banned** from this repo.

Scope: the AI assistant only. Harmony is Swift end to end (Swift 6.4):

- `Core/` — shared by the server and the apps: the data model and its functions (`HarmonyCore`), the agent harness, and the apps' data layer (`HarmonyClient`).
- `Server/` — `harmonyd`: the database of record (KwiftDB `SyncServer`, replicated across instances), sync to apps over QUIC, the reply worker, Alight Account sign-in, Hummingbird for HTTP.
- `App/` — the SwiftUI app for iOS and macOS, on `HarmonyClient`.
- `Tunnel/` — Harmony Tunnel: the agent that runs Work's tools and sends model requests on a person's computer, and its `harmony-tunnel` executable, with no UI, for macOS, Linux and Windows. The Mac app embeds this package's library and executable, never a copy; `harmony tunnel install` runs it standalone as a service of the platform's service manager.

Apps and server talk only through KwiftDB sync over QUIC bidirectional streams. Never WebSocket, never an HTTP API for app data. The one exception: model requests made with an account's logins go through its tunnel agent over a dedicated QUIC stream the agent opens to the server (../../docs/apps/Sources/HarmonyDocumentation/Data.swift, Model requests through the tunnel): the server never sends one itself, nor a login's token refresh or sign-in exchange, not even as a fallback. No JSON in anything Harmony owns: data and sync are KwiftDB values, and HSR's calls between scripts, App plugins, the tunnel agent and the server are Kten. JSON appears only in traffic with services outside Harmony (AI providers through the AI SDK, cloud and code-host APIs and the CLIs that only speak JSON). Prompts live in Markdown files.

**Pure Swift, no Xcode.** Everything builds with SwiftPM. No `.xcodeproj`, no xcodegen, no `project.yml`, no `xcodebuild`, no `devicectl`, no Xcode IDE. Never touch plists by hand; `harmony` generates what a bundle needs.

Build and install Harmony with Alight Build (`swift-packages/alight-build`, the `alight` command line), and manage a local `harmonyd` with the `harmony` CLI (`Tools`): starting, stopping, restarting, logs and env. Never start, stop or kill `harmonyd` any other way.

## Building and the local server

- `alight build harmony --platform <p>` builds without restarting anything. Platforms: `ios`, `mac`, `catalyst`, `server` (harmonyd for this computer), `linux` (harmonyd for Linux). Use it to check that your changes compile. Build `alight` with `swift build --package-path swift-packages/alight-build --product alight`.
- `alight install harmony --platform mac|catalyst` builds and installs the app in `~/Applications`; `--platform server` builds harmonyd and restarts the local one (`harmony local restart`). Never `ios` (below).
- Harmony's apps and server are described in Alight Build's catalog (`Sources/AlightBuild/Catalog/Harmony.swift`): identities, permissions, entitlements, the tunnel agent the Mac app carries. Change them there, never with per-app build code.
- `harmony local status` shows what is running. `harmony local logs [-f]` shows the local server's log. `harmony local env` lists and sets the variables it runs with. `harmony local start`, `stop` and `restart` control it.

## Production

Production `harmonyd` runs on ACS in eu-west-3, in the staging environment, as `harmony-eu`, behind `harmony.alight.im`. Harmony runs and keeps its data only in the EU: never start it, store its data or copy it in another region. Its API keys and tokens are in ACS Secrets, each a list of keys (one per line, newest first), managed with `harmony server secrets list|add|remove`. Moving it to a properly managed ACS workload whose settings are `secret://` references, with nothing in plain text, is planned and not done yet. Release it as "Harmony's server" in `skills/deploy-tessera-services/SKILL.md` says.

The other `harmony server` commands (`status`, `logs`, `deploy`, `restart`, `stop`, `start`, `rollback`, `health`, `env`, `device-logs`), `harmony app publish`, `unpublish` and `built-in`, and `harmony get feedback --every-account` ssh to a box, and no box exists any more: they have nothing to act on until they move to ACS.

## Putting the iOS app on the iPhone

No certificate is required. Never ask for an Apple ID or password, and never sign with a developer identity. Build the unsigned IPA with `alight build harmony --platform ios --ipa` (pass `--scratch-path` to build outside the source tree). It lands in iCloud Drive as `HarmonyiOS-<version>-b<build>-unsigned.ipa`, and the user installs it from there.

Alight Build builds it with SwiftPM and KwiftBundle (`swift-packages/kwift-bundle`), never Xcode. The `Info.plist` and entitlements are generated from Harmony's manifest in Alight Build's catalog. The app is sealed ad hoc (no certificate) so it carries its entitlements to whatever signs it on install.

## UX first

Before building or changing anything a person sees, think it through as a product designer: what the person is trying to do, what they see and touch at each step, and how the best popular apps (Apple's own apps first, then ChatGPT, Notion, Linear, Slack and the like) handle the same moment. Follow the platform's conventions and those apps' patterns unless there is a clear reason not to, and say so when deviating. Never pick an implementation because it is the quickest to write: if a shortcut looks or behaves worse than what people expect (a banner drawn inside a sheet, an error printed inline, a control in an odd place), it is wrong.

## Fixing bugs

- A bug the user reports on one screen is rarely about that screen. Before changing anything, find where it actually comes from (the shared modifier, color, component or system the screen uses), then find every other place that shares that cause, and fix it there, once.
- Never patch the symptom where it showed up (a color, a padding or a flag on the one screen) while the cause stays in place for everything else.
- When it is unclear where the problem lives, or the fix would change something shared, ask the user where it happens before writing code. Don't guess and ship a local workaround.

## Sign-in storage

Harmony never decides where Alight Account sign-ins are stored. Alight Account's library decides from the process (the Keychain for the apps, `~/.alight` for `harmony`, the standalone tunnel and any other CLI, service or daemon; root AGENTS.md, Alight Account credentials). Harmony code calls `AlightAccountClient` or `AlightAccountSessions` and never passes a store, path, keychain group or flag, never reads a credential store directly, and never writes a sign-in file of its own. A process asks for an access token of its own client (`harmony`) and keeps it in memory; it never copies, prints or logs a credential. `harmony login` is how a person signs a computer in.

## Every feature is controllable

When Harmony gains a feature, the `harmony` CLI (`Tools`, ../../docs/apps/Sources/HarmonyDocumentation/CLI.swift: the server and data commands) and the HSR plugin (`Plugins/HSR`, the `HSR.*` API agents script) gain the ability to control it too, in the same task: read its state and make every change the apps can make. A feature only the apps can drive is unfinished.

## Code

- Idiomatic Swift 6.4 with native structured concurrency only: actors, async/await, task groups, `AsyncSequence`, `Clock`. No locks, `@unchecked Sendable`, Dispatch, Combine, completion handlers or stored unstructured tasks.
- Typed APIs per the Swift API Design Guidelines. Small files, each type in its own file, with thorough doc comments.
- Nothing may be POSIX-only: Windows, Android and the web must stay reachable.
- Run only the one or two tests a change touches (`swift test --filter`). Never run full suites locally; CI runs them.

## Errors

Handle every single error. An error is either thrown on to the caller or caught and turned into something a person or the log sees: the actual error, with what failed. Nothing fails silently.

- No `try?`, ever: use `try` and let it throw, or `do`/`catch` and handle it.
- No empty `catch`: every `catch` does something with the error (throws it on, logs it with its text, shows it, or answers it to the model or the caller).
- A message shown or answered for a failure carries the real error (`"\(error)"` or its `localizedDescription`), never a vague "something went wrong".
- An error a person sees is always a banner (AlightUI's `\.showBanner` or `.errorBanner`), never inline: no red text, warning rows or error labels inside a sheet, form, list or composer. The view stays as it was, so the person can try again.
- Cancellation is an error too: catch `CancellationError` by name where stopping is expected, and say so.
- The `SwallowedErrorCheck` build plugin (`swift-packages/swallowed-error-check`) runs on every Harmony target and fails the build on a swallowed, forced or vague error. Never turn it off or route around it.

## If you run inside harmonyd

A Harmony agent run lives inside `harmonyd`; stopping it ends the run.

- Never run `harmony local stop`, `harmony local restart` or `alight install harmony --platform server` in the foreground. `harmonyd` waits for active runs to finish, your own included, so a foreground command hangs forever.
- After changing server code, run `alight build harmony --platform server`, and when it succeeds:

  ```sh
  nohup harmony local restart > ~/.harmony/logs/restart.log 2>&1 &
  ```

  It returns at once and restarts `harmonyd` as soon as no runs are active.

# Specs

Any spec is the rule. Read it before changing what it covers and do exactly what it says. If the spec does not say it, it does not exist: never invent a layout, encoding, convention or meaning to make a case work, and never route around a limit the spec sets. A case the spec does not cover is a question for the user, not a decision.

The specs: `../../docs/apps/Sources/HarmonyDocumentation/Data.swift` (data model, functions, worker, sign-in, server setup) and KiraDB's spec (`docs/kira-packages/Sources/KiraDBDocumentation/Specification.swift`) for sync and replication.
