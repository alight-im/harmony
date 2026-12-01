# Harmony Apps (plugins)

Status: design agreed with the owner on 2026-11-12. A first path runs end to
end, without Canvas or gestures (see "What runs today"). The iPhone benchmark
ships in the app, and its results may still change the transport details.

Apps can ship a SwiftUI UI, an on-demand Helper and a prebuilt HSR plugin for
Work; the UI and the Work plugin can call the same Helper, and both use
KwiftDB for durable data. Pages are Harmony's (PAGES.md), shown by Paper,
Harmony's native page editor (PAPER.md); an App reaches them through
`HarmonyPages` in its UI and `HSR.pages` in its plugin. Lifecycle, manifests and
typed tool APIs are specified in [`PLUGIN_ARCHITECTURE.md`](PLUGIN_ARCHITECTURE.md);
this document covers the SwiftUI UI plugin and its rendering host.

## What runs today

| Piece | Where |
| --- | --- |
| Wire format: `PluginNode` trees, `PluginPatch` keyed by identity, `PluginInbound`/`PluginOutbound`, Kten bytes | `Plugins/Wire` (`HarmonyPluginWire`) |
| Plugin SDK: `HarmonyPlugin.run(View)`, Kios archive → wire tree, patches, handles, `HarmonyPages` | `Plugins/Kit` (`HarmonyPluginKit`) |
| Apps: `HarmonyPluginSample` (counter, toggle, text field, list) and `Aven` (agent chats) | `Plugins/Kit/Sources` |
| Host: hidden `WKWebView`, WASI shim, SwiftUI rebuild of the tree, events back, benchmark | `App/Sources/HarmonyApp/WasmApps`, `Resources/host.html` |

Decisions made while building it:

- **The host draws with Apple's SwiftUI, not Kios.** Kios renders only in software (`ImageRenderer`), so `_ViewHost(archive:)` would draw bitmaps. The plugin converts its Kios archive into Harmony's own `HarmonyPluginWire` tree, and the App never imports Kios.
- **Harmony owns the wire format.** Kios's `_ViewArchive` stays an implementation detail of the plugin side; a new Kios case is a compile error in `ArchiveConversion`, not a silent gap on the host.
- **UI module ABI.** The UI module exports `harmony_alloc(len)` and `harmony_receive(ptr, len)` and imports `harmony.send(ptr, len)`. `main` calls `HarmonyPlugin.run`, returns, and WASI `proc_exit(0)` is caught so the instance stays alive. Messages cross the page as base64 (`callAsyncJavaScript` in, `webkit.messageHandlers.harmony` out).
- **Helper ABI.** The prebuilt Helper exports `hsr_alloc`, `hsr_free` and `hsr_receive`. The hidden page loads it with the UI and invokes it synchronously through `harmony.helper_call`. Work loads the same binary through the HSR plugin registry and releases the module after the operation.
- **Capabilities are typed messages.** Pages: the app sends `watchPages`, `savePage`, `deletePage`; the host answers `pages([PluginPage])` from the sync connection and keeps each page's section and project on save.
- **Toolchain.** Plugins build with the `swift-6.4.2-RELEASE` toolchain and its `swift-6.4.2-RELEASE_wasm` SDK. Xcode's Swift 6.4.0 can't use that SDK ("compiled module was created by a different version of the compiler").

Known gaps, until Kios adds them (asked of `kios-a9`):

- No text-field primitive: a text field resolves to text with a `write` handle, and the prompt is told apart by its half opacity.
- Slider, stepper and progress specs carry no values; the toggle's does.
- `Animation.spring` (the static property) is missing; `.spring()` works.
- Canvas, gesture worklets and hit-testing are not built. `GeometryReader` arrives as unsupported.

## What a Harmony app is

A full application, not a widget. Examples: a Notion-like editor, a
Freeform-like canvas, charts, an SVG editor. It needs custom drawing, rich
text editing, gestures at frame rate, huge virtualized lists and incremental
updates. The Apps page (`App/Sources/HarmonyApp/Apps`) is the storefront that
lists them.

## Placement

Harmony decides where an app shows; the app never knows or cares.

- Regular width, no conversation open: the app fills the main surface next to the sidebar.
- Regular width, in a conversation: a split, with the thin chat on the left and the app on the right, and a draggable divider.
- Compact width (phone): the app is a pushed page.

`AppModel` holds the open app. The shell picks the placement from the size
class. In the split, the model can call the app's tools and read its state, so
the chat and the app work on the same thing.

## The split: plugin logic in Wasm, everything visible native

| Plugin (Swift → Wasm, in a hidden WKWebView) | Harmony (native host) |
| --- | --- |
| Holds `@State`, `@Observable` models and server connections | Lays out, diffs, animates, draws and handles gestures and input |
| Runs `body` and resolves it into the node tree | Rebuilds nodes from the archive and runs `_ViewHost` |
| Sends an archive, then patches keyed by identity | Sends back only semantic events |

- Plugins are written in Swift against the KwiftUI API (Kios's SwiftUI) and compiled to Wasm.
- The **WKWebView is hidden** and never shows UI. It exists only because its web content process has a JIT, so Wasm runs at full speed. In-process JavaScriptCore has no JIT for third-party apps on iOS.
- The same KSwiftUICore code resolves on the plugin side and renders on the host side, so there is no hand-synced mirror of the view types.
- **Hard rule: the host never waits on the plugin inside a frame.** At 120 fps a frame is 8.3 ms, and a WebView message is an async round trip out of process.

### The cut: after resolution, before layout

The boundary is a view archive: `Codable` node records (identity path, kind,
data twin, children, handles), and then patches between two archives, keyed by
identity. Kios doesn't depend on Wasm or Kten; Harmony picks the byte encoding.

### UI state stays on the host

These are kept per frame, keyed by identity, and never round-trip:
- scroll offset and focus;
- the text editing buffer and selection;
- gestures in flight and pressed/hover states;
- animation progress and which rows of a lazy container are on screen.

The plugin only receives meaningful results:
- a handle fired (button, tap, `onSubmit`, a gesture ended);
- a binding was written, for example the new text;
- a drag ended at a point;
- a view appeared or disappeared;
- a `task` started or was cancelled.

### Interaction at 120 fps

1. **Interaction primitives are native and run on the host.** Scrolling, text editing, drag-to-reorder, pinch and pan of a canvas, and ink drawing (PencilKit-class). The plugin gets results such as "stroke committed" or "item moved to index 4", never per-frame events.
2. **`@GestureState` lives on the host.** When `body` reads it (say `.offset(drag.translation)`), the host computes that property every frame with a **worklet**: a small pure function exported by the plugin. The plugin's same Wasm module is loaded twice: in the WebView (JIT) for logic, and in-process in Wasmtime for the worklets. This works like React Native's Reanimated. A dragged card follows the finger at 120 fps, and the plugin hears about it when the drag ends.
3. **Updates are async and animated.** When a new archive arrives, the host animates from the current frame to it using the archive's `Transaction`. Plugin latency shows up as animation, never as a stutter.
4. **Custom `Layout`, `GeometryReader` and lazy rows use the last answer.** They become async requests (rows by index, content for a proposed size). A resize may lag one frame; a drag never does.

### Canvas, drawing and SVG editing

`Canvas` is SwiftUI's immediate-mode drawing view: one `GraphicsContext`
closure draws thousands of paths for the cost of one view. Its closure is
plugin code, so it can't run on the host per frame. Drawing and editing
apps work like Figma and Freeform:

1. **Committed content is a retained display list**, split into groups by element. The plugin resends only the groups that changed. The host keeps them as layers, so pan and zoom are only a transform.
2. **What is being edited is live on the host.**
   - On touch-down, the host asks the plugin what was hit. That is one async hop of about a millisecond, hidden in the first frame.
   - The plugin answers with the element and the parameter slots a drag changes (a transform, a control point).
   - Each frame, a worklet writes those slots and the host redraws only that group.
   - On release, the plugin commits the change and sends the new group.
3. **Freehand ink is a native host primitive.** The host draws the stroke in progress straight from the raw touches, including Apple Pencil's extra and predicted samples. The plugin receives the finished stroke as data (points, pressure, tool).
4. **With few elements, shapes can just be views** (`Path`, `.position`, `.gesture`). That gives hit testing, accessibility and animations for free. Selection handles, guides and inspectors work this way even when the artwork is in a `Canvas`.

SVG maps almost entirely onto `GraphicsContext`: paths, groups with
transforms, fills and strokes, gradients, clipping and opacity. Kios's
`KCoreSVG` could also let the host render SVG natively; how far along it is
hasn't been checked.

### Plugin process lifetime

- **Throttling:** WebKit throttles web views it considers hidden: it pauses `requestAnimationFrame`, throttles timers and may suspend the process. Public API to turn this off: `WKPreferences.inactiveSchedulingPolicy = .none` (iOS 17+), which keeps a web view that is idle and detached from every window running normally instead of suspending or CPU-throttling it. The iOS 27 SDK has no public setting about thermal state or Low Power Mode; hidden-page DOM timer throttling is only private SPI (`WKPreferencesSetHiddenPageDOMTimerThrottlingEnabled`), not usable in an App Store build. The benchmark must confirm that `.none` keeps full speed for a detached web view, and how thermal pressure affects it; if it doesn't, the WebView sits in the window hierarchy, tiny and transparent.
- **Process death:** iOS can kill the web content process under memory pressure (`webViewWebContentProcessDidTerminate`). The host keeps the last archive and all local UI state, so the screen doesn't change. The plugin restarts and restores from its own persisted data, so plugin state that matters must be persisted, not only held in `@State`.
- **Process count:** one WebView per plugin isolates plugins but costs memory. Several plugins can share one process if needed.

## What Kios adds to KwiftUI

The list was sent to the Kios lead session (`kios-a9`) on 2026-11-12, with
the owner's approval. Kios must keep every SwiftUI API exactly as Apple's, so
everything is additive, behind `@_spi(KiosRemote)`.

0. **Resolver portability.** The resolving side builds for `wasm32-wasi`:
   - an injectable clock instead of `DispatchTime` in `ViewHost`;
   - an embedder-supplied `AppStorage`/`UserDefaults` backend;
   - KCoreGraphics and the other dependencies checked for Wasm.
1. **Data twins on `_LayoutNode`.** Every primitive that installs a closure also records what it means as data:
   - paint: text runs, shape path and style, color, gradient, image, material, glass;
   - built-in layout parameters and the clip shape;
   - transforms as numbers, and effects and the color chain as operation lists;
   - `Animation` and `Transaction` as data.
2. **Archive and patches.**
   - `_ViewArchiver` resolves a `View` with its state storage into an archive, then into patches.
   - `_ViewHost.init(archive:)` and `apply(_:)` rebuild the nodes through the same primitives.
3. **Handles instead of closures.**
   - Actions, gesture endings, `onAppear`/`onDisappear`, `task`, `onChange`, `onSubmit` and `onPreferenceChange` become handles.
   - Remote bindings for `TextField`/`TextEditor`/`Toggle`/`Slider`/`Picker`: the host owns the live value.
4. **Per-frame interaction.** `@GestureState`, and the properties that read it, are evaluated through a `_WorkletEvaluator` protocol the embedder implements.
5. **Canvas.**
   - A recording `GraphicsContext` produces a display list split into groups, whose operations can read parameter slots.
   - A hit-test request goes to the plugin on touch-down.
   - A generic host-primitive node kind (a name plus data) lets the embedder add native pieces such as ink.
6. **Lazy containers and `GeometryReader`.** `dynamicChildren` becomes async requests.
7. **Tests.** Each scenario is rendered directly and also through archive → host, and the pixels must be identical. Existing Apple-parity tests stay green.

Suggested first milestone: items 0–3 end to end for `Text`, the stacks,
`Color`, shape fills, padding/frame and `Button`, with the round-trip pixel
test.

## Prior art

- **WidgetKit** serializes SwiftUI hierarchies and renders them in another process, but the format is private and there is no live logic: a tap runs an App Intent and produces a new snapshot.
- **Remote views** (`_UIRemoteViewController`, `CALayerHost`) show pixels from another process, not trees. They're private and people report interaction problems.
- **Patch** ([SwiftUI over the wire](https://patchrelease.com/blog/swiftui-over-the-wire)) is the closest match: Swift `body` in a Wasm sandbox, a mirror tree, and native SwiftUI rendering. Its gaps are what this design solves:
  - `Canvas`, continuous gestures and representables can't cross the boundary;
  - the guest builder and native renderer are hand-synced copies;
  - only about 82.5% of views convert.

## App Review

- Guideline 4.7 allows plug-ins and HTML5/JavaScript mini apps that aren't built into the binary. Running in WebKit makes the hidden WebView the permitted route, not just the fast one.
- 4.7.2 forbids extending or exposing native platform APIs to that software without Apple's permission. Plugins never call native APIs here: they send a tree and Harmony draws it. Still, native rendering plus capabilities could be read as "exposing", so this is a gray area.
- Apple's Mini Apps Partner Program is the formal path.

## Next steps

1. **iPhone benchmark**, before any spec detail is fixed:
   - `WKWebView` message round-trip latency and throughput for realistic patch sizes;
   - whether a hidden WebView keeps full speed and timers with `inactiveSchedulingPolicy = .none`, detached or in the window, and under thermal pressure;
   - what a Wasmtime worklet costs per frame;
   - memory per web content process;
   - whether `JSContext` exposes `WebAssembly` on iOS 27.
2. Harmony side, after the benchmark:
   - the WebView runtime and the archive transport;
   - capabilities (storage, network, the model's tools and the app's state for the chat);
   - placements and the event loop.

## Open questions

- Do downloadable third-party apps matter soon, or do first-party apps come first? Paper answered it for pages: it became native Swift inside Harmony (PAPER.md).
- Does plugin Wasm also run on the server, for example for tools while no device is open?

## Host pieces

Beyond the SwiftUI views Kios archives, an App UI draws two of the host's
own pieces, each a node kind written by hand on both ends
(`HarmonyPluginWire`, the host's renderer, `HarmonyPluginKit`'s views) until
Harmony runs on Kios, when the App's KwiftUI archive will reach the host's
KwiftUI as it is:

- **Glass**: a look `glass(shape:, interactive:)` (capsule, circle or
  rounded rectangle; `harmonyGlass` in the Kit); the host draws it with its
  platform's Liquid Glass.
- **Symbols**: a node `symbol(name:, size:, color:)` drawing one of the
  platform's symbols by name (`Image(systemName:)`); a missing name draws
  nothing and is logged.

## App UIs in chats

A chat keeps the App UIs opened from it (`conversations.openedApps`, the App
ids in the order first opened): opening an App's UI from a chat (Try on its
page, an `@App` mention, or a model's call to an App with a UI) adds it.

- The chat's header shows each such App's icon, small and circular, between
  the new-chat button and "…".
- Its UI stays loaded while the chat is on screen: tapping the icon shows it
  in a sheet (medium and large detents), live, used as normal; closing the
  sheet keeps it running for the next tap. Leaving the chat unloads it.

Paper, which is not an App, shows in a chat's header the same way when an
agent used the pages (PAPER.md, Paper in chats).
