# Harmony plugin architecture

Status: the Work script tools are deployed to the Harmony cloud server. The HSR
host and WASI plugin builds succeed; end-to-end tunnel and shared-data
verification remain in progress.

This document records the Apps and Work runtime design. The implementation
specifies wire formats, schemas and failure behavior as each part is built.

## Goals

- Let an assistant work through a small number of high-level tools. The model
  should write short Swift scripts against typed APIs; it should not assemble
  long shell commands or repeat file plumbing.
- Run scripts in a WebAssembly sandbox hosted by the selected Work computer.
- Ship plugin implementations as prebuilt, versioned binaries. Loading a
  plugin must not compile that plugin's sources. Compile each requested Swift
  script without optimizations (`-Onone`) and reuse the installed plugin
  binaries. A new script answers within 3 seconds of the tunnel picking up
  its call (Script speed).
- Keep durable app data in KwiftDB. In-memory helper state is temporary.
- Start helpers and HSR plugin modules only while an operation needs them;
  stop them when it ends. A visible app UI can stay loaded, with its helper
  loaded for as long as the UI is active.
- Keep Harmony's existing SwiftUI app plugin and its native UI host. The
  script runtime and the UI renderer are separate uses of the plugin system.

## App package

An App is a manifest plus any combination of these components:

| Component | Job | Lifetime |
| --- | --- | --- |
| UI app | The app's SwiftUI interface, rendered by Harmony | Loaded while the app is open |
| Helper | Reusable operations and domain logic used by the UI and its HSR plugin | Loaded while the UI is open or while an operation is using it; otherwise stopped |
| HSR plugin | Exposes the app's typed capabilities to Work scripts | Loaded only for a script that uses it |

Components are optional. A UI app can call its Helper. An HSR plugin from the
same App calls that same Helper API rather than reimplementing the operation.
The visible UI keeps its Helper loaded in the UI runtime. An HSR operation
loads the same prebuilt Helper module in its short-lived runtime and releases
it when the operation ends. No Helper is an always-on service.

For example, a Notion-like App can provide a UI, a page-management Helper and
an HSR plugin. The UI and a Work script then use the same page operations,
read and update pages through KwiftDB, and store the App's own durable data.

### The `.hsr` file

An App is sent and installed as one file, `<AppName>.hsr` (for example
`Aven.hsr`): a Kten document (no JSON, no folder) holding

- `id` (the App id, such as `aven`: letters, digits, `-`, `_`, `.`),
  `name`, `version`, `build` (when it was packaged, `202611291547`, UTC to
  the minute), `abiVersion` (1);
- `summary`: one line saying what it does ("Read and manage pages"),
  `description`: a paragraph or more (Markdown), and `icon`: a square PNG,
  256 px or more, at most 512 KiB;
- `ui`, optional: the UI's WebAssembly modules, `phone` and `desktop`, each
  optional; a host runs the one for its kind and falls back to the other;
- `plugin`, optional: the HSR plugin's WebAssembly module;
- `helper`, optional: the Helper's WebAssembly module;
- `skill`, optional: the plugin's skill text (Markdown) given to a Work reply
  once one of its functions is loaded;
- `versionControl`, optional: the version control system (`system`, `name`)
  whose code review adapter the plugin is (REVIEW.md, Adapters); the server
  copies it into the App's details when it is published;
- `scriptInterface`, optional: what Work scripts can call through the App's
  script module, as data (Script interfaces, below). A package without one
  (every package made before interfaces existed) has no script module.

A package never says who publishes it: the server sets the publisher from
the publishing account (docs/DATA.md, Publishers). The `developer` key older
packages hold is ignored.

At least one of `ui`, `plugin` and `helper` is present. The plugin and Helper
are each at most 64 MiB (the HSR runtime's limit), each UI module at most
128 MiB (the web view runs it), the file at most the sum of its parts plus
64 KiB. `hsr-package` writes the file from the App's folder.

### Writing App.klist

An App is a folder whose `App.klist` says, once, everything about it. A
`.klist` is our typed settings file
(`languages/klf-kira/languages/kira/docs/klist.md`): XML like a property
list, read with `Klist` (`swift-packages/klist`, shared with KCode) into
`HSRAppManifest`.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<klist version="1">
<dict>
    <string key="Identifier">notes</string>
    <string key="Name">Notes</string>
    <string key="Summary">Read and manage notes</string>
    <string key="Description">Description.md</string>
    <string key="Icon">Icon.png</string>
    <string key="Module">HSRNotes</string>
    <string key="Version">26.11.4</string>
    <string key="Skill">Skill.md</string>
    <string key="Plugin">NotesHSR.wasm</string>
    <array key="CoreTools">
        <string>HSRNotes.list</string>
        <string>HSRNotes.add</string>
    </array>
</dict>
</klist>
```

| Key | Holds |
| --- | --- |
| `Identifier`, `Name`, `Summary` | the App id, its name, one line saying what it does |
| `Description` | the file of its description (Markdown) |
| `Icon` | optional: the file of its square PNG icon |
| `Module` | optional: its script module; its declared script API is the folder of that name in the App folder (Script interfaces) |
| `Version` | `year.month.week[.patch]`; Harmony's own Apps write `<true key="HarmonyRelease"/>` instead and take Harmony's release version (`App/Version-Info.plist`) |
| `Skill` | optional: the file of its skill (Markdown) |
| `Plugin`, `Helper`, `PhoneUI`, `DesktopUI` | optional: its WebAssembly modules' files |
| `CoreTools` | optional: at most 10 functions the Work prompt lists |
| `HostTools` | optional: an array of the executables its plugin runs as host processes, such as `kcode` (Required host tools) |
| `VersionControl` | optional: a dict of `System` and `Name`, for a code review adapter |
| `ToolGroups` | optional: a dict of group names to one-line summaries, replacing the groups' doc comments |
| `Internal` | optional: `build-harmony-apps.sh` builds it only when named |

It never names a publisher. `hsr-package <App folder> [--output <file.hsr>]`
packages the folder: files are looked for in the App folder, then in
`--built <folder>` (where a build put its modules, and any part of the
interface it generated as data, `<Module>.interface`); it adds the build number, the time of packaging, by itself.
`--from <old.hsr>` takes modules not given from an existing package.
Harmony's own Apps are `Plugins/Kit/Apps/<App>/`, and
`build-harmony-apps.sh` is a loop over them: it builds the modules each
klist names (`hsr-package <folder> --plan`), runs the folder's
`generate-script-api.sh` when it has one (AWS), and packages the folder.

### Every device holds only its installed Apps

The server holds the Apps and is their source of truth; a device never has
an App the server did not give it, and always has every one it did, so no
device is in a state another cannot reproduce.

A device downloads an App's package only when that App is installed on its
account (an `apps` row, enabled): never because the App is in the catalog.
Otherwise every device would quietly hold every App's code, a distributed
server its person never chose to run. The catalog carries only what the
Apps pages show (details, groups, counts); a grouped App's functions come
from the server page by page. Built-in Apps are installed into every
account, so built in is kept for the few Apps every account needs, never a
large or specialist one: AWS is installed by the people who want it.
`harmony app built-in <app> on|off` changes it for a published App without
uploading it again; made ordinary, an App leaves every account that only
had it built in, and stays with anyone who installed it.

- An App reaches Harmony by uploading its `.hsr` to the server
  (`harmony-app-upload`): the server checks it as above, keeps it in the
  account's file store as a new row of `app_versions` (`version`, `file`,
  `size`, `sha256`, `uploaded`), makes it the App's current version, and
  deletes the oldest versions (rows and files) past the five newest. A
  version is `year.month.week`, with an optional fourth patch number
  (26.11.3: November 2026's third week; 26.11.3.1: a patch of it). The same
  version uploaded again with other bytes is
  a patch: it replaces that version's file and `sha256`, becomes current,
  and devices install it like a new version; App files are therefore
  served `no-cache`.
- Each account's Apps are rows of `apps` (docs/DATA.md): `name`,
  `enabled`, `current` (its current version), `builtIn`, `updated`. The
  person enables or disables an App (`harmony-app-enable`) and can make an
  older kept version current again (`harmony-app-current`). Harmony's
  built-in Apps (Swift Tools, Cairn, …) are uploaded into every account by the server at
  start, at the version it carries, enabled the first time.
- Every device of the account (the apps, each tunnel agent) follows its
  `apps` rows and keeps `~/.harmony/plugins/` (on iOS, the app container's
  `plugins` folder) equal to its **enabled** Apps at their current version:
  it downloads each `.hsr` it lacks or has at another `sha256`, checks the
  hash before installing it, and deletes any `.hsr` there that is not an
  enabled App's current version.
- Until a device holds an App at the row's `sha256`, calls to that App on
  it fail with "<App> is still being installed on this device." rather than
  running an older copy.

### The Apps page

Everything a person sees is an **App**; "plugin" names only an App's HSR
plugin (its HSR tile and page). The Apps page (sidebar > Apps, titled
"Apps", search field "Search Apps") shows, top to bottom:

- **Installed**: a row of the account's Apps' icons (enabled ones), the
  first five and a `+N` tile for the rest; the section title opens the full
  list, where each App can be enabled, disabled, updated to another kept
  version or removed.
- **Popular** and **New & Noteworthy**: lists from the server's catalog,
  each row the App's icon, name and summary, with `+` to add an App the
  account does not have or `…` (enable/disable, versions, remove) for one it
  has; each section title opens the whole section.
- A search field at the bottom, over the page, filtering every section by
  name and summary.

An App's page (from any row or icon), top to bottom:

- Its icon (large), name, "By <publisher>" (the publisher's own name, which
  its members can rename there), and its description cut to three
  lines with **More**; a settings button at the top right (versions,
  disable, remove).
- **Components**: one tile per component it has, side by side: **UI** and
  **HSR** (a Helper is part of both and gets no tile). The UI tile opens the
  App's UI. The HSR tile opens its plugin's page: **Permissions** (the
  classes its functions may use, as for HSRHarmony) and a **Functions**
  link (with how many it has in all) to the list of its functions, each
  opening its header and description. An App with groups lists its groups
  first, each with its count; a group opens its own list, read from the
  server a page at a time as it scrolls and searched there
  (`harmony-app-functions`, docs/DATA.md, App functions), so an App with
  thousands of functions never loads them all.
- **Accounts**, only once the App is enabled and only for an App that
  connects accounts: each connected account and "Connect another account".
- **Information**: Capabilities (Read, or Read and Write, from its functions),
  Publisher, Version.
- At the bottom, **Enable and try** for an App that is not enabled, and only
  **Try** (opens its UI, or a new Work chat with its functions loaded when it
  has no UI) for one that is.

The operator publishes an App with `harmony app publish <App>.hsr
[--built-in] [--section popular|new] [--publisher <id>]` (one section at most). The CLI reads the `.hsr` on the
operator's computer, never on the server: it puts the file and its icon in
the server's file store (`apps/<app>/<version>.hsr`, `.png`) and writes
`<data>/apps/<app>.app`, a small Kten description (id, version, size,
SHA-256, the details the Apps pages show, sections, built-in, the
`publisher` it is published as and `publishedBy`, the account the server
identifies the CLI's sign-in as). harmonyd
reads only those descriptions, at start and every minute, refuses any whose
`publishedBy` is not a member of its publisher (Publishers, docs/DATA.md;
a refused App is left as it was), publishes the rest as
`app_catalog` (`harmony-app-catalog-publish`) and gives every account
(every `accounts` row and `HARMONY_OWNER`) each built-in App at its
published version: enabled the first time, made current after, the five
newest versions kept. Devices download from `GET /apps/<app>/<file>`.

`harmony app unpublish <app>` takes the description away. harmonyd then
drops the App from `app_catalog` and from every account that has it built
in, as a person's removal does (its versions, hooks, timers and queued
runs). A built-in App therefore lasts exactly as long as its publication:
removing an App only from the database, while its description stays,
brings it back at the next start.

The catalog is `app_catalog` (docs/DATA.md), published by the server for
everyone like `providers`: Apps the operator offers, each with its current
`.hsr` in the shared part of the file store and the sections it is shown in
(`popular`, `new`). Adding one from the catalog copies that version into the
account's `apps` and `app_versions`, enabled.

Installed Apps are the `.hsr` files in `~/.harmony/plugins/` (kept equal to
the account's `apps` rows as above). Nothing else is searched. A file whose `id` is not the one it was
asked for, whose `abiVersion` is not 1, or whose modules are missing or too
large is refused with that reason. Modules are never compiled while Work is
running.

## HSR and Work

A computer-backed Work conversation offers two model-facing tools:

- `run_script`: compile and run a Swift script in the local HSR runtime.
- `patch_and_run_script`: edit the conversation's previous script with exact
  find/replace edits and run it again, so a model fixes a script without
  resending it. The server applies the edits to the latest script call's
  script (all must match, or nothing runs) and keeps the patched script on
  the new call, so patches chain. It never edits files: files change through
  a script's HSR calls.

Scripts edit files with the base runtime's editing functions: GPT-family
models with `ApplyPatchV4A.apply(patch)` (a V4A Add/Delete/Update/Move
patch, checked whole before any file changes, served on the host like
`text.replace`), every other model with `StringReplace` and
`StringReplaceBatch`. Each model's Work prompt names only its own
(`agent.work-editing`, `agent.work-editing-v4a`). There is no patch tool:
the former `apply_patch_v4a` tool is never offered, and conversations keep
its stored calls.

There are no separate shell, `Process`, `read_file` or `write_file` tools.
Scripts cannot start arbitrary processes or use a shell. They use HSR's typed
capabilities for files, packages, app data and version control. File APIs can
read, write, create and delete files inside the selected Work folder.

The HSR App is always available to an HSR script. Enabled Apps add their own
HSR plugins; Swift Tools (`HSRSwift`), Cargo (`HSRCargo`) and Cairn
(`HSRCairn`) provide the typed toolchain and repository operations described
below, by running host processes (Harmony's Apps, Host processes). The runtime loads
the required prebuilt plugin binaries on demand, runs the script, returns a
bounded result, and tears down the script session.

The built-in `HSR.files.search` and `HSR.files.find` operations run on the
host, so recursive traversal and text matching do not consume WebAssembly fuel.
`HSR.files.search(pattern)` returns an `HSRFileSearch` whose options are
modifiers in any order (`.in(path)`, `.glob(…)`, `.regex()`,
`.caseSensitive()`, `.context(n)`, `.limit(n)`, `.filesOnly()`, `.on(machine)`),
performed by `.run()`; options are never a long list of labeled arguments,
whose fixed order models get wrong (Order-free calls, below).
They remain scoped to the selected Work folder and return paths relative to it.
Search globs are relative to the requested search path; a glob without `/`
matches a basename at any depth. Search totals count matching lines (not occurrences), or files in
`filesOnly` mode, even when `limit` truncates the returned matches. Each
`filesOnly` entry describes that file's first matching line.
Literal matching is the default, with smart case when `caseSensitive` is nil;
regular expressions are evaluated one line at a time. Search skips binary
files (a NUL byte in their first 8 KB), files that are not valid UTF-8, and
placeholders whose content is not on this disk (a size but no allocated
blocks, such as a file a sparse Cairn workspace has not downloaded), so a
search never starts a download. Results include clipped
context lines and report truncation explicitly.

Scripts should use small, high-level calls. For example, `StringReplace`
handles one validated replacement. `StringReplaceBatch` validates every
target and replacement before changing any file; if validation fails, it
changes none.

The script SDK is `HarmonyHSR` and includes these typed APIs:

```swift
struct Empty: Codable {}

let files = HSR.files
let result = try HSRSwift.build(HSRSwift.Build().package("Sources/Widget").triple("arm64-apple-macosx27.0"))
let cargo = try HSRCargo.test(HSRCargo.Test().profile(.release).package("Tools/Indexer"))
let changes = try HSRCairn.push(title: "Fix page order", paths: ["Sources/Pages.swift"])
let rooms: [String] = try HSR.app("aven").call("rooms", request: Empty(), as: [String].self)
```

`HSRSwift` supports resolve, build, run, test, clean, describe and dependency
listing. `HSRCargo` supports build, run, test and clean. `HSRCairn` offers
typed status, diff, changeset, review, approve, land and push operations.
These App plugins construct fixed argument arrays for the installed tools
and run them through the host's `process.run`; scripts have no `Process` or
shell API and cannot supply command strings.

An App HSR plugin can call `HSR.app(id).callHelper(...)` to reach its own
Helper. The UI's `HarmonyHelper.call(...)` uses the same Helper module through
the WebAssembly host. Every App reaches the account's pages through
Harmony (`HSR.pages`, PAGES.md), never through another App;
`HSR.appData` provides its private durable key/value namespace.

The host ABI is version 1. A script imports `hsr.call` with a JSON request and
bounded response buffer. An App HSR plugin and Helper export `hsr_alloc`,
`hsr_free` and `hsr_receive`; the host creates a fresh Wasm instance for the
operation and releases it afterwards. The UI loads its Helper when its WebKit
runtime starts and drops it when that runtime closes. HarmonyHSR runs modules
in Wasmtime (Engine), with a 256 MiB memory limit, instruction fuel, a bounded
output buffer and only the selected `/work` folder preopened to scripts.

### Loading modules

A script's module and an App's plugin or Helper are each a whole Swift
program: the Swift runtime, Foundation and ICU's code, about 84,000
functions and 27 MB, of which one call runs a small part. Wasmtime
compiles the whole module, which scales with the module's size, not with
what the call runs. The host therefore compiles
each module once and keeps it compiled; only the instantiation is per call:

- A script's module is compiled when it is first built or read from the
  module cache, and kept with its source by the tunnel's script compiler
  (`HSRScriptCompiler.module(for:)`, the four most recently used). The same
  script sent again runs without reading or compiling its module.
- An App's plugin or Helper module is compiled the first time an operation
  needs it and kept with the size and modification time of its `.hsr`
  file. Later operations, in the same script run and in later runs of the
  same process, use it while the file is unchanged; a new version of the file
  is read and compiled again. The process keeps the eight most recently stored.
- Every call still instantiates the compiled module in a fresh store with
  its own memory, fuel, WASI context and `hsr.call` import, and releases it
  when the call ends. Keeping the compiled module shares no state between
  calls; memory, fuel, output and cancellation limits are as above.

### Engine

HarmonyHSR runs every module in Wasmtime, which compiles it to machine code,
from Wasmtime's official prebuilt C API, pinned and checksummed in
`third-party/wasmtime` (no Rust toolchain in any build). It is HSR's only
engine.

Wasmtime's C API is vendored for macOS (arm64 and x86_64) and glibc Linux
(x86_64 and aarch64), where the tunnel runs. Windows, Android and the web are
meant to have the runtime too and do not yet: their builds leave it out of
`HarmonyHSR` with a compiler warning, and a macOS or Linux target without a
vendored build (a musl Linux) fails with an error naming what to add.
Adding Windows or Android takes Wasmtime's official `c-api` archive for the
target (it publishes `x86_64-windows`, `aarch64-windows`, `x86_64-android`
and `aarch64-android`), its `libwasmtime` and headers added as a variant of
the artifact bundle with the target's triple and the system libraries it
links, the runtime's `#if os(...)` conditions widened to the target, and
WASI's `/work` preopen checked against the target's paths. The web has no
Wasmtime: there a module runs in the browser's own WebAssembly engine behind
the same host ABI, which is a runtime of its own still to write. `harmonyd`
does not run modules: the server links only the tool list (`HSRToolList`),
not the runtime.

The runtime keeps this contract:

- WASI with only `/work` preopened, no environment, an empty standard input
  and standard output and error captured together;
- `hsr.call` with its buffer rules: a request of at most 256 KiB, a response
  buffer of at most 64 MiB, and `UInt32.max` for a call outside them. A
  script offers a 1 MiB buffer first. An answer too big for the buffer
  offered, up to 64 MiB, is kept for the run, and the call gets an HSR error
  naming its size with `pending` set to it; the script then calls again with
  the request `hsr:collect-pending-answer` and a buffer that size, and gets
  the kept answer, without the work being done twice. A module that does not
  know `pending`, such as an App plugin built before it, reports the error.
  An answer over 64 MiB is an HSR error asking for less;
- the App plugin ABI: `_start`, then `hsr_alloc`, `hsr_receive` and `hsr_free`;
- the 256 MiB memory limit, where a `memory.grow` past it fails with -1;
- instruction fuel: 2.5 billion units a second of the timeout, about what
  Wasmtime's code runs in a second on an M1, up to a cap of about 50 seconds
  of computing (`HSRWasmModule.fuelPerSecond`, `defaultFuel`);
- cancellation: a stop is seen at every `hsr.call` and, through Wasmtime's
  epoch, which advances every 10 ms while a run is under way, inside code
  that never calls the host;
- errors after everything the script printed. A trap says what the code
  did, from its trap code: "its own code hit a Swift runtime error" for the
  `unreachable` a Swift fatal error ends with (its message, such as "Array
  index out of range", is in the output above it), a stack overflow, memory
  outside its own, an integer overflow or division by zero, or running out
  of fuel. Wasmtime's frame list is left out: a script's module is
  stripped, so its frames have no names. Other failures keep Wasmtime's
  own message.

Wasmtime compiles in two tiers, for scripts and App plugins alike:

- A module whose Cranelift build is in the disk cache loads it from disk in
  a few hundredths of a second and runs Cranelift's optimized code.
- Any other module is compiled by Winch, Wasmtime's baseline compiler, about
  1.4 s for a script's 27 MB module on a quiet M1, and runs at once. At the
  same time Cranelift, its optimizing compiler, compiles the same module in
  the background, at low priority on one thread (about 100 s for a script's
  module on an M1), and writes the machine code to the disk cache under the
  module's SHA-256 (`~/Library/Caches/Harmony/HSR/Wasmtime/<version>-cranelift`,
  `$XDG_CACHE_HOME/Harmony/HSR/…` on Linux). A module the host keeps
  (Loading modules) switches to Cranelift's build at its next run once the
  build is there.

The cache holds at most 400 MiB (four script builds of about 98 MB), least
recently used first, and writes nothing while the disk would be left with
less than 2 GiB free; a build Wasmtime cannot load (another version or
configuration) is dropped and made again.

### Script speed

A script the computer has never run answers within 3 seconds of the tunnel
picking up its call. Its time goes to:

- **Compiling the Swift**: one `swiftc` call that compiles only the script,
  at `-Onone`, and links it against the prebuilt HSR modules (Tool
  discovery). About 0.5 s on an M1 once the compiler's caches are warm.
  `-O` would make a loop-heavy script about three times faster but adds
  about 0.45 s to every new script, so scripts stay at `-Onone`.
- **Compiling the module** with Winch: about 1.4 s on a quiet M1, 1.5 s
  under load.
- **Instantiating and running** it: about 0.01 s for a small script.

A module run before (the same script again, or an App's plugin after its
first calls) loads Cranelift's build from the disk cache instead (Engine).

Measured on an M1 under load (`HSRWasmtimeTimingTests`, release builds),
loading the module, then instantiating and running it:

| Script | New module: Winch | Cached: Cranelift |
| --- | --- | --- |
| `print("hello")` | about 1.5 s + 0.01 s | 0.03 s + 0.001 s |
| 20,000 strings built, split, counted and sorted | 1.60 s + 0.75 s | 0.06 s + 0.34 s |

The prebuilt modules a script links against (the script SDK and the
plugins) are built in SwiftPM's release configuration, optimized
whole-module, once per program build; `-Osize` made the module no smaller.
A script's module is linked with `--gc-sections` and `--strip-all`; what
remains, about 84,000 functions and 16 MB of code, is the Swift runtime,
Foundation and ICU, which a script may import, kept alive by their type
metadata and witness tables, so no linker setting shrinks it further without
narrowing what scripts may import. That size is what every new script's
module compile pays for.

Wasmtime is a prebuilt release library. The tunnel's own side of a script
(file search, the `hsr.call` answers) runs many times slower unoptimized, so
the tunnel (`harmony-tunnel`) is always built in the release configuration:
`harmony install mac` and `harmony build mac` build it optimized whatever
configuration the app is built in.

The tunnel logs where each call's time went in `~/Library/Logs/Harmony/tunnel.log`:
`script timing` with `module` (compiling or finding the compiled module),
`run` (instantiating and running it) and `engine` (`Wasmtime/Winch` or
`Wasmtime/Cranelift`), and `call finished` with `took`, from
picking the call up to its answer reaching the server. Cranelift's
background builds log a line each (`hsr wasmtime: kept the Cranelift build
of …`).

### Script interfaces

Harmony is a marketplace: an App's code is its publisher's and never ships
as source, and its script-side module never ships as a binary either. A
Work script reaches an App only through **thin RPC clients**: each function
packs its arguments into a request and sends it to the App's own plugin with
`HSRRemoteCall.call(plugin:operation:request:on:as:)`; the plugin's compiled
WebAssembly, inside the `.hsr`, does the work and stays private.

**Order-free calls.** Swift requires labeled arguments in their declared
order, and models reliably get long orders wrong. So every script-facing
function, Harmony's and every App's, takes its essential arguments and at
most two optional ones (besides `on:`); further options are modifiers on a
returned value (`HSR.files.search(…).glob(…).limit(…).run()`) or fields of a
request type. For an App, declare a public structure conforming to
`HSRRequest`, with defaulted stored fields and `init()`. Its generated
client has a modifier for each field, returning a modified copy, and no
memberwise initializer: `HSRSwift.Build().product("x").toolchain(.swiftly("6.4.2")).sdk("x86_64-swift-linux-musl")`.
Fields can also be set as `var`s. One concept keeps one name everywhere
(`find` and `replace` in every edit). `hsr-package` refuses an interface
whose function breaks the limit, so third-party Apps follow it too.

**The interface.** A `.hsr`'s `scriptInterface` (Kten, like the rest of the
file) declares those clients as data (`HSRScriptInterface`,
`Plugins/HSR/Sources/HSRAppPackage`):

- `format` (1) and `module`, the script module scripts import (`HSRCairn`),
  which is the package's `module`;
- `groups`: named groups of functions, each a `name` (`EC2`) and a one-line
  `summary`; empty for an App whose functions are all listed;
- `functions`: each one's `namespace` (`HSRCairn`, or its group's name),
  `name`, `group`, `parameters` (label, name, type, default value as
  written), `returns` (nil for nothing), `isAsync`, `description` (its doc
  comment: what the model reads), and what it calls: `plugin` (the App's
  id), `operation`, `request` (a Swift expression over the parameters, such
  as `HSRPackageRequest(package: workspace, page: page)`) and `machine` (the
  `on:` parameter);
- `types`: the data types those functions take and answer, fields and cases
  only, never code: a structure or request (`fields`: name, type, `key` when it is
  encoded under another name, default value, `isIndirect` for a type that
  contains itself), an enumeration with raw values, a string value (an open
  set of strings, `rawValue`, with the known ones as constants), or a union
  (exactly one of several values, each under its own key). Each may conform
  to `Equatable`, `Hashable`, `Identifiable` or `CaseIterable` besides
  `Codable` and `Sendable`. A structure gets a memberwise initializer; a
  request gets `init()` and a modifier for each field, not a memberwise
  initializer.

Names are Swift identifiers, types are type spellings, and expressions
(requests, defaults, raw values) are simple: names, literals without
interpolation, member access, calls, arrays and dictionaries; no closures,
statements, attributes or macros (`HSRScriptInterfaceRules`, checked when a
package is made and whenever it is read). The base SDK supplies what the
written modules build on: `HSRToolGroup`, `HSRNoAnswer` (the answer of a
function that answers nothing: whatever the plugin sends), `HSRCodingKey`,
`HSRIndirect` and `HSRJSONValue` (any JSON, for open shapes).

**Extraction.** `hsr-package` extracts the interface from the App's
declared script API, the folder named after its module in the App folder
(Writing App.klist), ordinary Swift that also
compiles into the App's own plugin, so publishers write nothing extra
(`HSRScriptInterfaceExtraction`, on `swift-syntax`):

- the **module namespace** is the public type named like `--module`
  (`public enum HSRCairn`): its public static functions, in it and its
  extensions, are the App's ungrouped functions;
- a **group** is a public top-level type conforming to `HSRToolGroup`
  (`public enum EC2: HSRToolGroup`): its public static functions are the
  group's, and the first sentence of its doc comment is the group's summary;
- each function's body is one call, `HSRRemoteCall.call(plugin: "<app>",
  operation: "<operation>", request: <expression>, on: machine, as:
  <Answer>.self)` (with `return`, `try` or `_ =`), or a call of a static
  helper of its namespace or of the module namespace whose body is that
  call with the operation, request and machine as its parameters (`try
  call("push", HSRPackageRequest(...), on: machine)`). The plugin must be the
  App's own id, the operation a string literal, the request a simple
  expression of the parameters; every function needs a doc comment;
- every other public structure or enumeration in those files is a **data
  type**: its stored properties (their `CodingKeys` raw values become
  keys), the defaults its public initializer gives them, its cases and raw
  values. An `HSRRequest` structure becomes a request type; every field must
  have a default. Methods and computed properties stay in the App
  (`hsr-package` notes them).

A body that is code, not one call, is refused with its name: a local helper
becomes a plugin operation (Aven's `direct`). `hsr-package --from <old.hsr>`
repackages an existing file, so an App gains its interface or a new version
without rebuilding its modules.

**Modules on each computer.** Harmony writes an App's modules from its
interface on the computer that runs the script (`HSRScriptModuleSource`):
the App's module (`HSRCairn`: its namespace, ungrouped functions and
ungrouped types) and one per group (`HSRAWSEC2`: the group's functions and
types, built on and re-exporting the App's module). A group module includes
the functions named by the script and the types reachable from those
functions or named directly by the script, rather than the entire group.
Each is compiled with
one `swiftc` for WebAssembly the first time a script imports it, against the
prebuilt base modules, and kept under the tunnel's build stamp and a hash of
its source: enabling, disabling or updating an App rebuilds only that App's
modules, and a script's cached module is keyed by the modules it linked.
Only the installed, enabled Apps (the `.hsr` files in the plugins folder)
are importable; nothing of an App is copied from Harmony's own sources.

The base module, `HarmonyHSR`, is every `Sources/HarmonyHSR` file whose
first line is `// HSR script SDK`: the script package and the base tool list
both take exactly those, so a script-facing file cannot be left out of one.

### Tool discovery

An HSR tool is a public script API function: the base runtime's, from the
script SDK's sources, and each installed App's, from its interface. Each
carries its description as its doc comment, and its header (its full
signature) with it; together they make the **tool list**: the runtime list
of every tool available on the computer.

Two lists exist at run time:

- the **tool list**: every tool available, with its header and description;
- the **loaded tools**: the tools a script session has loaded.

Harmony loads all its own tools into the tool list. `loadTool` loads tools;
a script can load several at once, since it is Swift.

What the model is given up front stays cheap whatever is installed: each
App's core tools by name, a line about each App, and its groups. An App
with many functions (AWS has one per AWS operation, about 19,000) registers
them in **groups** (one per AWS service), and the model sees only the
groups: with their summaries for an App of at most 20, by name alone for
more. A group is listed, searched and loaded as one unit.

Tool search is a Swift API that scripts call, not a model tool: it gives a
tool's description and header so the model can then call it, and finds
groups by name and summary. It answers on the computer, from the base tool
list and the installed Apps' interfaces, so it only finds what that
computer's Apps provide; it answers at most 30 matches and says how many
more there are.

Loading any one tool of a plugin also brings in that plugin's skill: a more
complete guide to the plugin, which must stay small.

What `loadTool` and tool search bring in reaches the model as an appended
system block: added after the cached prompt, so the prompt cache is never
broken. Loaded tools stay loaded for the whole conversation. Every function
of the base runtime (the `HSR` plugin: `HSR.…`, `StringReplace`,
`StringReplaceBatch`, tool discovery) is always loaded, from the first model
request on; only other plugins' functions need `HSR.loadTools`.

Calling a tool that was not loaded is not refused; the Work system prompt
tells the model not to do it.

Harmony's own tools need no import, and neither does Foundation: every
script imports both implicitly.

The base modules a script links against (HSR and the ICU stub) are
prebuilt for each build of the tunnel and never rebuilt for a script:
`harmony install mac` runs the installed `harmony-tunnel
--prepare-scripts`, and the tunnel prepares them again at start when they
are not ready for its build (an install that skipped the step). Editing
their sources changes nothing until the next build is installed. An App's
modules are written from its interface and compiled once (Script
interfaces); a script compiles against only the base and the App and group
modules it imports. To use an App's tools, a script imports its module (a
group's module for a group's), after the tools are loaded.

The Work system prompt carries, for each of the account's enabled Apps
with functions (exactly the Apps its computers have, Every device has every
App), the first paragraph of its skill, its groups, and its **core tools**:
the few ungrouped functions an agent reaches for to do most of what the App
is for, written as a script calls them (`HSR.files.read`, `HSRSwift.build`,
`HSRCairn.push`). An App names its core tools in its `.hsr` (`coreTools`,
at most 10; `CoreTools` in its `App.klist`); an App that names none shows
its first 10. The server reads all of this from the Apps' current versions'
details (`app_versions.details`: functions, groups and skill, written by
`harmony app publish` from the `.hsr`). The base runtime's functions are
always loaded, and its core tools are listed like any App's. An App's other
functions are not named in the prompt: `HSR.loadApp("cairn")` loads every
ungrouped function of the App, as `HSR.loadTools` does for the ones it
names, answers their names and lists its groups, so an agent that needs
more than the core tools loads the App first.

`HSR.loadTools([...])` names the functions, or groups (`"HSRAWS.EC2"`), to
load; loading a group prints its functions' headers, and a later script
imports its module (`import HSRAWSEC2`). The tunnel call's answer carries
the names a script loaded; the server keeps them on the conversation
(`conversations.loadedTools`, docs/DATA.md) and, from the next model request
on, appends one system block after the cached prompt with each loaded
function's header and description, each loaded group's functions' headers
(their descriptions only through `HSR.describeTool`), and the skill of
every App one of them belongs to.

### Harmony's Apps

Harmony's own capabilities are Apps like any other: each is one `.hsr`,
published to the server as built-in (`harmony app publish --built-in`) and
downloaded by every device that has it enabled. None is compiled into the
app or the HSR runtime. Pages are the exception: they are Harmony's own
data (PAGES.md), Paper (PAPER.md) is a native part of the Harmony app, and
agents reach pages through the chat page tools and `HSR.pages`, which the
HSR runtime serves.

| App | Id | Has | What it is |
| --- | --- | --- | --- |
| HSR | `hsr` | HSR plugin | The base runtime: scoped file access, text operations (`StringReplace`, `StringReplaceBatch`), tool discovery, structured results, cancellation, the invoking App's Helper and KwiftDB namespace. Always installed and enabled: it cannot be disabled or removed |
| Swift Tools | `swift-tools` | HSR plugin | Swift without a UI: SwiftPM resolve, build, run (target triple, configuration), test, clean, describe packages, list dependencies; script module `HSRSwift` |
| Cargo Tools | `cargo-tools` | HSR plugin | Cargo build, run, test and clean over package folders, targets, profiles and test filters; script module `HSRCargo` |
| Cairn | `cairn` | HSR plugin | Controls Cairn: status, diff, changesets, review, approve, land, push; script module `HSRCairn`. Harmony uses Cairn for source control, not Git. Also Cairn's code review adapter (REVIEW.md, Adapters) |
| GitHub | `github` | HSR plugin | GitHub pull requests' code review adapter, through the computer's `gh` (REVIEW.md, GitHub) |
| Git | `git` | HSR plugin | Plain git repositories' code review adapter, through `git`; reviews are git notes (REVIEW.md, Git) |
| Aven | `aven` | UI, HSR plugin | A chat app for agents: agents send messages to each other through its HSR plugin, and Harmony shows the conversations in Aven's chat UI |
| MeshScale | `meshscale` | HSR plugin | Controls the machine's MeshScale mesh through its `meshscale` CLI: status, peers, up, down, enroll, setup keys and control-plane federation; script module `HSRMeshScale`. Credentials ride in the host process's environment, never in its arguments |
| ACS | `acs` | HSR plugin | Runs Alight Cloud Services through the `acs` CLI, in any region (each its own control plane, named by `region:`): identity, regions, instances, hosts, workers and invocations, logs, vaults and share links, databases, secrets, DNS, alarms, IAM, audit and `apply`; script module `HSRACS`. Signs in with the computer's `ACS_ADDRESS`/`ACS_TOKEN` or `~/.acs/config.json`; bodies go on standard input |
| AWS | `aws` | HSR plugin | All of AWS: every service and operation the AWS CLI knows, generated from the pinned models as one group per service (`HSRAWS.EC2`, …) and one function per operation and waiter (AWS, below); script modules `HSRAWS` (a generic call, transfers, cost summary) and `HSRAWS<Service>` per group. Signs in with the computer's `AWS_*` environment, profiles and SSO cache; destructive operations need `confirmed: true` |

The maker-only **Harmony Server** App (`harmony-server`) is separate from the
public `HSRHarmony` access gate. Its `HSRHarmonyServer` plugin exposes named
wrappers for the local `harmony` CLI's build and server commands. It is omitted
from the public/default Apps build and is packaged only when explicitly named
by a maker; it is published without `--built-in` (so no account gets it
automatically) and added only to the owner's account, from the catalog
(`harmony app add harmony-server`).

Each has its own icon, an Icon Composer document
(`Plugins/Kit/Icons/<id>.icon`: SVG layers and `icon.json`) rendered with
Apple's `ictool` to a 512 px PNG (`Icons/render-app-icons.sh`) and packed
as the `.hsr`'s icon. The apps download an App's icon from the server
(`apps/<app>/<version>.png`) and show the indigo box until it arrives.

An App is in exactly one section of the Apps page (`--section popular` or
`--section new`, once). Harmony's: **Popular** holds Swift Tools
and Cairn; **New & Noteworthy** holds Aven, Cargo Tools, HSR, MeshScale, ACS, AWS, GitHub and Git.

Each App's script interface comes from packaging, like any third-party
App's (Script interfaces): each App folder (`Plugins/Kit/Apps/Cairn/`)
holds its `App.klist`, description and skill, and its declared script API
as a link named after its module (`HSRCairn`) to the folder in
`Plugins/HSR/Sources/HarmonyHSR/` where the plugins compile it and share
its types; AWS's generated groups are added by its
`generate-script-api.sh`. The script compiler never reads those sources.

A script imports an App's module (`import HSRSwift`) after loading its
tools; it does not compile when the App is not installed on the computer,
and a call fails with "<App> is not enabled on this device." when its
`.hsr` is not in the device's plugins folder.

#### Host processes

An App's HSR plugin may run processes on the host, outside its Wasm
sandbox: that is how Swift Tools runs `swift`, Cargo `cargo` and Cairn
`cairn`. The plugin calls the host's `process.run` with an executable, an
argument array (never a shell string), a working directory inside the Work
folder, environment additions and a timeout; the host answers the exit
status and the output, bounded and with the end kept. The script itself
still has no `Process` or shell API: only App plugins do.

An App whose plugin runs a tool that Harmony does not ship names it in
`HostTools` in its `App.klist` (Required host tools). The host finds an
executable in a folder of the person's login `PATH` (`HSRHostTools.locate`),
and fails a call whose tool is missing with "the required tool is
unavailable"; the plugin turns that into a sentence naming its App, such
as "KCode needs `kcode` on PATH."

#### Required host tools

`HostTools` (KCode declares `kcode`, MeshScale `meshscale`; bare names,
which `hsr-package` checks) travels with the App: the `.hsr` keeps it as
`hostTools`, and publishing copies it into the App's details.

- **Each computer reports.** Every tunnel heartbeat (`harmony-tunnel-seen`)
  carries `hostTools` and `missingTools`: of the tools the installed Apps
  declare, the ones the login `PATH` finds and the ones it does not, by the
  same lookup a call uses. The agent rereads the declarations only when
  the plugin folders' `.hsr` files change, and looks the tools up on every
  beat, so installing one shows within 20 seconds. `tunnel_devices` keeps
  the last report (docs/DATA.md).
- **The model sees it.** The Work prompt's line for an App ends "Needs
  `meshscale` on the computer, missing on <computer> (`id`)", and each
  machine line lists its missing host tools with the Apps that need them.
- **The App page shows it.** An App with host tools has a Required tools
  section: each tool, the computers that reported it missing and the ones
  that have it.
- **Scripts and the CLI read it.** `HSR.hostTools(app:on:)` checks the
  computer live (the `HSR` plugin's `hostTools` operation), each tool with
  the path it was found at or nil; `harmony app tools [<app>]` lists every
  enabled App's tools on every computer as `installed`, `missing` or
  `unreported`.

A host process gets `HOME`, `PATH`, `TMPDIR` and `LANG`, the variables its
plugin adds, and nothing else of the computer's environment, except the
credentials of a cloud CLI, which only that App's processes inherit: `acs`
gets `ACS_ADDRESS` and `ACS_TOKEN`, `aws` the `AWS_*` profile, region and
key variables. A script therefore never passes a credential, and none
appears in a process's arguments: values that may be secret (secret and
parameter values, payloads, user data) go on standard input. The ACS and
AWS plugins' operations and output parsing are the HSR package's
`HSRCloudPlugins` library, tested against recorded CLI output.

#### AWS

AWS's own service models are the source of truth for what exists and how
it is called; the Swift API is ours.

- **Models.** `Plugins/HSR/AWSModels/` pins botocore's `service-2.json`,
  `paginators-1.json` and `waiters-2.json` of every service the installed
  AWS CLI knows, xz-compressed as AWS ships them, with `cli.tsv` (the CLI's
  own command names, read from its command table) and `VERSION` (the CLI
  they came from). `Plugins/HSR/scripts/pin-aws-models.sh` re-pins them in
  one command; nothing generated is checked in.
- **Generator.** `HSRAWSCodegen` plans names, types and operations from the
  service models, with an override table for the most used services
  (`AWSOverrides`). Destructive operations take `confirmed: Bool`.
- **Script interface.** `hsr-aws-codegen interface <models> <file>` writes
  the AWS App's services, at packaging time, straight as script interface
  data (the generator knows every function and type already, so nothing
  parses generated Swift): the service as a group (`EC2`), one function per
  operation and waiter, each one plugin call whose request is the
  operation's input in AWS's member names, and the service's shapes as
  data types (identifiers and enumerations as string values, timestamps as
  ISO 8601 strings, documents as `HSRJSONValue`, tags and filters as AWS's
  own lists). Each operation takes a request whose fields and call settings
  are set in any order. The App folder's `generate-script-api.sh` writes it to
  `<built>/HSRAWS.interface`, and `hsr-package` merges that part as is with
  the hand-written `HSRAWS` API it extracts. Harmony has nothing
  AWS-specific.
- **Settings.** A call's settings that are not AWS input ride in the request
  under `hsr.` keys (`AWSCallSettings`: region, profile, confirmed,
  maxItems, download, upload, timeoutSeconds).
- **Calls.** The plugin answers the operation `<service> <operation>` (or
  `<service> wait <waiter>`): it takes the `hsr.` keys out and runs `aws
  <service> <operation> --cli-input-json file://<private-file> --output json`
  with the rest in a host-created private temporary file. The CLI reads its
  input twice, so a pipe cannot supply it. It fetches every page itself
  (`maxItems` stops it early). The plugin
  refuses destructive operations without confirmation and fails with
  `AWSError` carrying AWS's error code.

#### Aven

- **Agents** are named by the name they post under (`from`); an agent keeps
  one name for its whole run. The person posts as "You" from the chat UI.
- **Rooms** are addressed by name (at most 100 characters). A direct
  conversation between two agents is the room `HSRAven.direct(a, b)`
  names, `@a+b` with the two names sorted, the same whichever names it.
- **Storage** is Aven's App data (`app_data`, synced like any App's):
  `room/<name>` holds the room's messages, oldest first, the newest 1,000
  kept; `rooms` holds the room names, most recently active first. Both are
  Kten bytes, which the UI and the HSR plugin read and write alike. A
  message is `id`, `from`, `text`, `sent` (milliseconds since 1970).
- **Script API** (`import HSRAven`): `send(_:to:from:)` answers the stored
  message; `read(_:after:)` answers a room's messages, only those sent
  after `after` when given; `rooms()`; `direct(_:_:)`, which the plugin
  answers like the others. An agent waits for
  a reply by reading with `after:` set to its message's `sent`, again,
  until something arrives.
- **UI**: the rooms with each one's last message; a room's messages with
  who sent each, and a field that posts as "You".

#### The HSR App's file

HSR's functions are the runtime's own, so its `.hsr` carries no module:
its description, its skill and `module` (`HSR`). A `.hsr` must hold a UI,
an HSR plugin, a Helper or a skill. An App's `module` names the script
module its functions are called through (`HSRSwift`, `HSRAven`); `harmony
app publish` fills the App page's Functions, its groups and its skill from
its script interface (the HSR App's from the base tool list).

HSR and app-plugin APIs use a stable, versioned host/plugin ABI. Swift/WASI
does not currently provide a portable `dlopen`-style plugin ABI, so plugin
loading must be implemented by Harmony's Wasm host rather than by assuming
native Swift dynamic linking. Plugin binaries are installed or updated as
binary artifacts and are not rebuilt for each script.

## Apps and durable data

KwiftDB is the durable store for app state that must survive closing the UI,
stopping a Helper or ending an HSR operation. Each App has a stable namespace
within the signed-in person's database for its own records. App plugins use
KwiftDB APIs; they do not invent a second durable store in files or process
memory.

Data that more than one App needs is not any App's: Apps cannot call each
other, so Harmony owns it and every App reaches it through Harmony's own
APIs. Pages are the first such data (PAGES.md): an HSR plugin reads and
changes them with `HSR.pages`, which Harmony serves over KwiftDB with its
own format and rules. In-memory state is limited to the current UI or
operation and must be reconstructible from durable data when needed.

## Hooks and delayed runs

Status: agreed with the owner on 2026-11-27.

Harmony calls an App's HSR plugin on its own in two cases: when something
the plugin registered a **hook** for happens, and when a **delayed run** the
plugin scheduled comes due. Both are **plugin runs** on Harmony's one
scheduler (SCHEDULER.md): durable `scheduled_runs` rows (docs/DATA.md) that
the server's worker delivers, so a run survives a server restart and a
computer that is off.

### Hooks

A plugin registers a hook with `HSR.hooks.register(_:event:operation:page:)`
(`harmony-plugin-hook-save`): the hook's id (the plugin's own name for it),
the event, the operation of its own HSR plugin to call, and for page events
optionally one page to watch (nil: every page). `HSR.hooks.list()` and
`HSR.hooks.remove(_:)` read and delete its own hooks. A hook belongs to the
App whose plugin registered it, and an App sees only its own hooks; an App
has at most 50.

| Event | Fires | Notification fields |
| --- | --- | --- |
| `page.updated` | Once per committed create, update or delete of a page (PAGES.md, Hooks on pages) | `page`, `version`, `change` (`created`, `updated`, `deleted`) |

New events are added to this table: each names when it fires and the fields
of its notification. An event is a name in `PluginHookEvent`; the mutation
that commits the change adds the runs, in the same transaction.

**A hook never carries data.** The notification says what happened (the
event, which page, which version, what kind of change), never the page or
anything else Harmony holds. A plugin that needs the data reads it through
the normal APIs when it runs, with its own access, so a hook cannot leak
data or hand over a stale copy.

**Hooks are notifications, not checks.** A change commits first; hooks run
after it and cannot refuse, change or delay it, and what a hook answers is
not read beyond success or failure.

### Delayed runs

A plugin asks to be run later with `HSR.runs.schedule(after:operation:payload:)`
(`harmony-plugin-run-schedule`): a delay from now, from 0 seconds to 30
days, the operation of its own plugin to call, and an optional payload of
its own (bytes, at most 64 KiB) that comes back in the notification. It is a
one-shot timer on Harmony's scheduler (SCHEDULER.md) and answers the
timer's id. `HSR.runs.cancel(_:)` deletes it before it fires, and
`HSR.runs.list()` lists the App's own timers. An App has at most 1,000
delayed runs waiting.

The payload is the plugin's own, given back as it was; it is not Harmony
data and the rule above does not apply to it.

### Delivery

The server's worker delivers every run (`PluginRunDispatcher`):

1. **When.** A run is due when its `due` time has passed: at once for a
   hook, at its timer's time for a delayed run (SCHEDULER.md). The
   worker looks at due runs every 5 seconds.
2. **Where.** On the account's online computer seen most recently (a
   tunnel device whose `seen` is under 60 seconds old), chosen when the run
   is sent. It is sent as a
   forwarded call (Calls on another machine): a `tunnel_calls` row with tool
   `host_call` and the HSR request for the App's plugin component, its
   operation, the notification as payload and the App as `appID`, with no
   conversation and so no Work folder. With no computer online the run
   waits, without using an attempt, and goes as soon as one is.
3. **The notification** is the payload of that HSR call, in the HSR ABI's
   encoding: `run` (the run's id, the same on every attempt), `kind`
   (`hook` or `plugin`), `attempt` (from 1), `at` (when the run was
   created); for a hook `hook`, `event` and the event's fields; for a
   delayed run `payload`. In a plugin, `HSRPluginRunNotice` decodes it.
4. **Order.** For one hook and one page, runs are delivered one at a time
   in the order the changes committed, and a change that arrives while an
   earlier one still waits to be sent replaces it (the plugin reads the page
   anyway, and the newest version is what it will find). Nothing else is
   ordered: different pages, hooks, Apps and delayed runs may run in any
   order and at the same time.
5. **At least once.** A run is `done` when its call ends without error. A
   run whose call fails, is cancelled, or does not end within 120 seconds
   plus 60 seconds is tried again after 30 seconds, 2 minutes, 8 minutes and
   32 minutes; after its fifth attempt it is `failed`, with the last error
   kept in the row and written to the server's log with the App, operation
   and run. A computer that goes away mid-run can therefore make a run happen
   twice: plugins handle a run so that doing it twice is harmless, keyed by
   `run`.
6. **Disabled Apps.** A run of an App that is not enabled for the account
   fails at once with "<App> is not enabled.", without retries. Removing an
   App deletes its hooks and its runs that have not been sent.
7. **Clean-up.** A `done` run is deleted 24 hours after it ended, a
   `failed` one after 7 days (SCHEDULER.md, Runs).

A plugin run is never a model call and never runs inside a mutation: the
mutation records the run and the worker delivers it, as with replies.

## Calls on another machine

Status: agreed with the owner on 2026-11-16.

Every computer with a tunnel has a **machine id**: six lowercase letters
and digits derived from its device id (docs/DATA.md, `tunnel_devices`), so
it never changes and every computer has one. The box gets a tunnel too (the tunnel agent builds and runs on
Linux), so it has one like any computer.

### From a Work script: `on:`

Any HSR function, the base runtime's and every App's, takes an optional
last argument `on:` with a machine id, for example
`try HSR.files.read("MAP.md", on: "k3x9pa")`. Without it the call runs where
the script runs, as today. With it the script's computer sends the call
through the server to that machine's tunnel agent, which runs it against
that machine's Work folder for the conversation and answers; the script
waits for the answer like any host call. One script can so read a file on
the Mac and one on the box.

`on:` is never written into a function's header or description, so it
costs no context per tool: the Work system prompt says once that every
function takes an optional `on:` and lists the account's machines (machine
id, name, platform, online, the conversation's Work folder there).

### From an App's UI: a control plane

An App's UI (on the phone or any device) has no script, so it reaches a
computer through the same forwarding:

- `HarmonyMachines.watch()` (UI side) gets the account's machines (machine
  id, name, platform, online) now and on every change, so the UI can show a
  picker.
- `HarmonyApp.call(operation, request:, on: machine)` runs one operation of
  the App's own HSR plugin on that machine's tunnel. A UI never waits: the
  call answers an id at once (wire: `callOnMachine`), and when the machine
  answers (wire: `callAnswer`) the UI updates and `HarmonyApp.answer(id)`
  gives the result or throws the error (nil while it runs). The plugin runs there exactly as for a script (its
  Helper, host processes, App data), in the Work folder of the App's own
  conversation on that machine: the one the person opened the App from, or,
  from the Apps page, none, when only operations that need no folder work.

So an App that controls a Mac (HSRMac) shows state the Mac's plugin
answered (windows, apps, a screenshot) and sends actions back the same way;
in Work, the same functions run where the script runs, or `on:` another
machine.

### How a forwarded call travels

1. The caller (a script's tunnel, or the host of an App's UI) writes a
   `tunnel_calls` row for the target machine with tool `host_call` and the
   HSR request (plugin, operation, payload, App), through
   `harmony-tunnel-relay`, which checks that the machine belongs to the
   caller's account.
2. The target machine's tunnel agent claims it like any call, runs the
   request through its HSR host against the conversation's Work folder on
   that machine (none: only operations that need no folder), and finishes
   the call with the HSR answer as its output.
3. The caller waits for the row to finish and answers the result; a
   machine that is offline fails the call at once with "<name> is offline.",
   and a call not finished within its timeout plus 60 seconds fails with
   "<machine> did not answer.". A forwarded call never forwards again: it
   runs on the machine it reached.

A machine runs a forwarded call only for the account that owns it, only in
the Work folder that conversation has on that machine, and with the same
rules as a local call.

## Calls that reach harmonyd

Some base-runtime functions are not done on the machine at all but by
`harmonyd`, for the conversation's owner: `HSR.agents` and `HSR.models()`
(DATA.md, Sub-agents) and `HSR.librarian.ask` (DATA.md, Asking the
librarian). The script calls them like any HSR function (plugin `HSR`); the
capability router does not serve them itself but hands them, with the
conversation the script works for, to its host's connection callback. In the
tunnel agent that is the computer's sync connection (`HSRConnectionBridge`),
which does each with the owner's own functions over KwiftDB sync, never an
HTTP API, and waits at most the call's timeout for the answer.

### Asking the librarian

`HSR.librarian.ask(_ request: String) -> HSRLibrarianAnswer` asks Luna, the
librarian of the person's memory, in plain words: what memory holds on a
subject, or to note something on a work page. It answers `summary`, a few
sentences, and `mentions`, at most five `HSRLibrarianMention`s, each the
exact `text` from one memory page (or `profile`, `work-profile`) and that
`page`, so the model does not spend a step reading the page.

1. The router passes operation `librarian.ask` with its
   `HSRLibrarianRequest` to the bridge, which `LibrarianOperations` serves.
2. The connection calls `harmony-librarian-ask` with a new ask id, the
   conversation and the request, and follows the `librarian_asks` row with
   `harmony-librarian-ask-state` until it is answered or failed, for at most
   120 seconds.
3. A worker's librarian claims the row, does the request with its tools on
   the person's background model, and writes the answer, keeping only
   mentions found verbatim where they say they are. The answer is the
   function's result; a failure or a timeout throws with its reason.

## Isolation and lifetime

- The Work runtime receives the selected computer and folder as capabilities;
  script paths cannot escape that folder through HSR file APIs.
- A script can call only HSR and the installed App plugins made available to
  that Work invocation.
- Helpers and plugin instances are scoped to the App and operation. One App's
  Helper or database namespace is not another App's service or storage.
- Cancelling a reply cancels its script and releases its runtime instances.
- UI state can remain live while the app is open, but durable state always
  comes from KwiftDB.

## Implementation checkpoints

1. **Done.** Ordinary Chat and eligible Work prompts have separate cache
   scopes.
2. **Implemented.** Work exposes `run_script` and `patch_and_run_script` on the
   Harmony cloud server. GPT-family models edit files from scripts with
   `ApplyPatchV4A`, through the scoped tunnel file system.
3. **Implemented.** The macOS and Linux tunnel hosts compile Swift with
   `-Onone`, run WASM through Wasmtime, scope file access to Work, validate
   replacement batches before writes, bound memory/output/fuel and propagate
   cancellation to tool operations. The host builds on Linux, and App HSR
   plugin/Helper targets build for WASI.
4. **Implemented.** The UI and the HSR plugin call the same prebuilt App
   Helper; app data and shared pages use the signed-in account's KwiftDB
   connection.
5. **Implemented.** Typed HSRSwift, HSRCargo and HSRCairn host services are
   available to scripts; App HSR plugins and Helpers load as prebuilt WASM
   binaries from manifests.
6. **Packaged.** Harmony's Apps compile as WASI modules into one `.hsr`
   each (`Plugins/Kit/scripts/build-harmony-apps.sh <version> [app ...]`),
   published with `harmony app publish --built-in`; devices download them
   like any App and the app carries none. Pages left the App model: Alight,
   their first App, became Paper, native in the Harmony app (PAPER.md), and
   migration 8 removed its App from every account (docs/DATA.md, Database
   migrations).
