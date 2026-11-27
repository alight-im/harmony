import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyPluginWire
import Logging
import Observation
import SwiftUI
import WebKit

/// Runs one Wasm app in a hidden web view and holds the tree it shows.
///
/// The web view never draws: it exists because its web content process has a
/// JIT. `host.html` instantiates the module with a small WASI shim, runs its
/// `main` (which starts the app's runtime), and then relays bytes: the host
/// sends each Kten-encoded ``PluginInbound`` as base64, and the module's
/// replies come back the same way through the `harmony` message handler.
///
/// The host never waits on the app to draw: the tree on screen is the last
/// one received, and a patch lands, animated, when it arrives.
@MainActor
@Observable
final class WasmAppHost {
  enum Status: Equatable {
    case loading
    case running
    case failed(String)
  }

  /// The tree the app last sent, with every patch since applied.
  private(set) var tree: PluginNode?
  private(set) var status = Status.loading
  /// What the module printed or logged, newest last, capped.
  private(set) var log: [String] = []

  /// The hidden web view; the benchmark can place it in the window to compare.
  @ObservationIgnored let webView: WKWebView
  @ObservationIgnored private var environment = PluginEnvironment(isDark: false, width: 0, height: 0)
  @ObservationIgnored private var pongs: [Int: CheckedContinuation<Void, Never>] = [:]
  @ObservationIgnored private var nextPing = 0
  @ObservationIgnored private var started = false
  /// The account's data the app may read and write; nil in previews and tests.
  @ObservationIgnored private let connection: HarmonyConnection?
  /// Signals ``run()`` the first time the app asks for the pages.
  @ObservationIgnored private let pageRequests = AsyncStream.makeStream(of: Void.self)
  /// Signals ``run()`` the first time the app asks for its private durable data.
  @ObservationIgnored private let appDataRequests = AsyncStream.makeStream(of: Void.self)
  @ObservationIgnored private let appID: String
  /// The pages as the server last sent them, so a save keeps what the app does not see (section, project).
  @ObservationIgnored private var pageRecords: [String: PageRecord] = [:]

  /// - Parameters:
  ///   - app: the App's UI and Helper modules.
  ///   - connection: the account's sync connection, for the pages capability.
  init(app: WasmApp, connection: HarmonyConnection?) {
    self.appID = app.id
    self.connection = connection
    let configuration = WKWebViewConfiguration()
    // An idle web view outside every window keeps running at full speed instead of being suspended or throttled.
    configuration.preferences.inactiveSchedulingPolicy = .none
    let relay = WasmAppRelay()
    configuration.userContentController.add(relay, name: "harmony")
    configuration.setURLSchemeHandler(
      WasmAppSchemeHandler(module: app.module, helper: app.helper), forURLScheme: WasmAppSchemeHandler.scheme)
    webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
    relay.host = self
    navigation.host = self
    webView.navigationDelegate = navigation
  }

  /// Hears load failures the page cannot report (``WasmAppNavigation``).
  @ObservationIgnored private let navigation = WasmAppNavigation()

  /// Loads the module, then starts the app with `environment`.
  func start(_ environment: PluginEnvironment) {
    self.environment = environment
    guard !started else { return }
    started = true
    var components = URLComponents()
    components.scheme = WasmAppSchemeHandler.scheme
    components.host = "app"
    components.path = "/host.html"
    components.queryItems = [URLQueryItem(name: "app", value: appID)]
    guard let url = components.url else { fail("The app's Helper could not start."); return }
    Self.logger.debug("wasm app loading", metadata: ["app": "\(appID)"])
    webView.load(URLRequest(url: url))
  }

  /// Tells the app the host's appearance or size changed.
  func update(_ environment: PluginEnvironment) {
    guard environment != self.environment else { return }
    self.environment = environment
    if status == .running { send(.environment(environment)) }
  }

  func fire(_ handle: PluginHandle) { send(.fire(handle: handle)) }

  func write(_ handle: PluginHandle, _ value: PluginValue) { send(.write(handle: handle, value: value)) }

  /// Adds a line to the app's log, for what the host could not do for it.
  func report(_ line: String) { append(line) }

  /// Sends `payload` bytes to the app and waits for `replyBytes` back; returns the round trip.
  func ping(payload: Int, replyBytes: Int) async -> Duration {
    nextPing += 1
    let id = nextPing
    let clock = ContinuousClock()
    let begin = clock.now
    await withCheckedContinuation { continuation in
      pongs[id] = continuation
      send(.ping(id: id, payload: Data(count: payload), replyBytes: replyBytes))
    }
    return clock.now - begin
  }

  /// Counts how many 1 ms JavaScript timers fire in `milliseconds`, to see whether WebKit throttles the hidden page.
  func timerRate(milliseconds: Int) async throws -> Double {
    let result = try await webView.callAsyncJavaScript(
      "return await timerRate(ms)", arguments: ["ms": milliseconds], contentWorld: .page)
    return (result as? NSNumber)?.doubleValue ?? 0
  }

  private func send(_ message: PluginInbound) {
    let data: Data
    do { data = try PluginCodec.encode(message) } catch {
      fail("A message for the app could not be encoded: \(error)")
      return
    }
    Task {
      do {
        // The page answers with what went wrong inside the app, if anything.
        let problem = try await webView.callAsyncJavaScript(
          "return receive(message)", arguments: ["message": data.base64EncodedString()], contentWorld: .page)
        if let problem = problem as? String, !problem.isEmpty {
          fail("The app did not take a message: \(problem)")
        }
      } catch {
        let detail = (error as NSError).userInfo["WKJavaScriptExceptionMessage"] as? String
        fail("The app did not take a message: \(detail ?? error.localizedDescription)")
      }
    }
  }

  // MARK: From the page

  func pageSaid(_ body: Any) {
    guard let fields = body as? [String: Any], let kind = fields["kind"] as? String else { return }
    switch kind {
    case "ready":
      Self.logger.debug("wasm app ready", metadata: ["app": "\(appID)"])
      status = .running
      send(.start(environment))
    case "message":
      guard let text = fields["data"] as? String, let data = Data(base64Encoded: text) else {
        fail("A message from the app was not base64 data.")
        return
      }
      do {
        receive(try PluginCodec.decode(PluginOutbound.self, from: data))
      } catch {
        // The app and this host disagree on the message format: nothing it
        // sends can show, so say so instead of spinning.
        fail("A message from the app could not be decoded (\(data.count) bytes): \(error)")
      }
    case "print":
      append(fields["text"] as? String ?? "")
    case "error":
      fail(fields["text"] as? String ?? "The app stopped.")
    default:
      break
    }
  }

  private func receive(_ message: PluginOutbound) {
    switch message {
    case .tree(let node):
      tree = node
    case .patch(let patch):
      guard tree != nil else { return }
      withAnimation(patch.animation.map(Self.animation)) { tree?.apply(patch) }
    case .log(let text):
      append(text)
    case .pong(let id, _):
      pongs.removeValue(forKey: id)?.resume()
    case .watchPages:
      watchPages()
    case .watchAppData:
      watchAppData()
    case .savePage(let page):
      savePage(page)
    case .deletePage(let id):
      guard let connection else { return }
      Task {
        do { try await connection.deletePage(PageTarget(page: id)) } catch { append("Deleting a page failed: \(error.localizedDescription)") }
      }
    case .saveAppData(let value):
      saveAppData(value)
    case .deleteAppData(let key):
      deleteAppData(key)
    case .ask(let page):
      if let onAsk { onAsk(page) } else { append("Ask AI is not available here.") }
    case .applyTextStyle(let editor, let style):
      if let coordinator = editors[editor]?.coordinator {
        coordinator.apply(style)
      } else {
        append("No editor named \(editor) to apply \(style.rawValue) to.")
      }
    case .dismissKeyboard:
      dismissals += 1
      focusedEditor = nil
    case .watchMachines:
      machineRequests.continuation.yield()
    case .callOnMachine(let call, let machine, let request):
      callOnMachine(call, machine: machine, request: request)
    }
  }

  // MARK: Machines

  /// Signals ``run()`` the first time the app asks for the machines.
  @ObservationIgnored private let machineRequests = AsyncStream.makeStream(of: Void.self)

  /// Once the app asks, sends the account's machines now and on every
  /// change (PLUGIN_ARCHITECTURE.md, From an App's UI: a control plane).
  private func runMachines(_ connection: HarmonyConnection) async {
    var requests = machineRequests.stream.makeAsyncIterator()
    guard await requests.next() != nil else { return }
    do {
      for try await snapshot in connection.tunnelDevices() {
        let now = Minter.system.now()
        send(.machines(snapshot.value.map { device in
          PluginMachine(
            machine: device.machine, name: device.name, platform: device.platform.rawValue,
            online: device.isOnline(at: now))
        }))
      }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      append("The machines stopped syncing: \(error.localizedDescription)")
    }
  }

  /// Forwards one of the app's HSR host requests to `machine` and sends
  /// the app its answer, or why there is none.
  private func callOnMachine(_ call: String, machine: String, request: Data) {
    guard let connection else {
      send(.callAnswer(call: call, answer: nil, error: "Machines are not available here."))
      return
    }
    Task {
      do {
        let answer = try await connection.relayToMachine(
          machine, request: request, conversation: nil, timeout: TunnelCallInput.defaultTimeout,
          now: { Minter.system.now() })
        send(.callAnswer(call: call, answer: answer, error: nil))
      } catch {
        send(.callAnswer(call: call, answer: nil, error: error.localizedDescription))
      }
    }
  }

  // MARK: Editors

  /// The App editor that has the keyboard, by name; nil when none.
  var focusedEditor: String?
  /// Counts the App's requests to dismiss the keyboard; editors resign when it changes.
  private(set) var dismissals = 0
  /// Called for Ask AI with the page to attach (ALIGHT.md, Ask AI).
  @ObservationIgnored var onAsk: (@MainActor (String?) -> Void)?
  @ObservationIgnored private var editors: [String: WeakEditor] = [:]

  /// Remembers the editor named `editor`, for the App's style requests.
  func register(editor: String, _ coordinator: WasmRichTextCoordinator) {
    editors[editor] = WeakEditor(coordinator: coordinator)
  }

  private struct WeakEditor {
    weak var coordinator: WasmRichTextCoordinator?
  }

  // MARK: Pages

  private func watchPages() {
    pageRequests.continuation.yield()
  }

  private func watchAppData() {
    appDataRequests.continuation.yield()
  }

  /// Serves the app's capabilities while the screen shows it: once the app
  /// asks for the pages, sends them now and on every change. Run it from the
  /// view's task; it returns when that task is cancelled.
  func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.watchStart() }
      if let connection {
        group.addTask { await self.runPages(connection) }
        group.addTask { await self.runAppData(connection) }
        group.addTask { await self.runMachines(connection) }
      }
      await group.waitForAll()
    }
  }

  /// Gives the app up when its page has not said it is ready within
  /// ``startDeadline``, instead of the screen loading forever.
  private func watchStart() async {
    do { try await Task.sleep(for: Self.startDeadline) } catch is CancellationError {
      // The screen closed before the deadline.
      return
    } catch {
      fail("Waiting for the app to start failed: \(error)")
      return
    }
    guard status == .loading else { return }
    fail("The app did not start within \(Self.startDeadline.components.seconds) seconds: its page never said it was ready.")
  }

  private func runPages(_ connection: HarmonyConnection) async {
    var requests = pageRequests.stream.makeAsyncIterator()
    guard await requests.next() != nil else { return }
    do {
      for try await snapshot in connection.pages() {
        pageRecords = Dictionary(snapshot.value.map { ($0.page, $0) }, uniquingKeysWith: { $1 })
        send(.pages(snapshot.value.map(Self.page)))
      }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      append("The pages stopped syncing: \(error.localizedDescription)")
    }
  }

  private func runAppData(_ connection: HarmonyConnection) async {
    var requests = appDataRequests.stream.makeAsyncIterator()
    guard await requests.next() != nil else { return }
    do {
      for try await snapshot in connection.appData(app: appID) {
        send(.appData(snapshot.value.map(Self.appData)))
      }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      append("The app's data stopped syncing: \(error.localizedDescription)")
    }
  }

  private func savePage(_ page: PluginPage) {
    guard let connection else { return }
    let record = pageRecords[page.id]
    let blocks: [PageBlock]
    do {
      blocks = try page.blocks.map(PageBlock.init(plugin:))
    } catch {
      append("Saving a page failed: \(error)")
      return
    }
    let save = PageSave(
      page: page.id, parent: page.parent, title: page.title, icon: page.icon, section: record?.section, blocks: blocks,
      order: page.order, project: record?.project, at: Minter.system.now())
    Task {
      do { try await connection.savePage(save) } catch { append("Saving a page failed: \(error.localizedDescription)") }
    }
  }

  private func saveAppData(_ value: PluginAppData) {
    guard let connection else { return }
    let save = AppDataSave(app: appID, key: value.key, value: value.value, at: value.updated)
    Task {
      do { try await connection.saveAppData(save) }
      catch { append("Saving app data failed: \(error.localizedDescription)") }
    }
  }

  private func deleteAppData(_ key: String) {
    guard let connection else { return }
    Task {
      do { try await connection.deleteAppData(AppDataTarget(app: appID, key: key)) }
      catch { append("Deleting app data failed: \(error.localizedDescription)") }
    }
  }

  private static func page(_ record: PageRecord) -> PluginPage {
    PluginPage(
      id: record.page, parent: record.parent, title: record.title, icon: record.icon,
      blocks: record.blocks.map(PluginPageBlock.init), order: record.order)
  }

  private static func appData(_ record: AppDataRecord) -> PluginAppData {
    PluginAppData(key: record.dataKey, value: record.value, updated: record.updated)
  }


  /// Stops the app with `reason` and the last lines it printed: a Swift
  /// trap prints its "Fatal error: …" to stderr just before the module
  /// stops, and that line is what says why.
  /// Stops the app with `reason`, shown on its screen and logged.
  func fail(_ reason: String) {
    let printed = log.suffix(3).joined(separator: "\n")
    status = .failed(printed.isEmpty ? reason : "\(reason)\n\n\(printed)")
    append(reason)
    Self.logger.error("wasm app failed", metadata: ["app": "\(appID)", "reason": "\(reason)", "printed": "\(printed)"])
  }

  private func append(_ line: String) {
    log.append(line)
    if log.count > 200 { log.removeFirst(log.count - 200) }
    Self.logger.debug("wasm app said", metadata: ["app": "\(appID)", "line": "\(line)"])
  }

  private static let logger = Logger(label: "harmony.wasm-app")
  /// How long the page may take to say it is ready before the app is given up.
  private static let startDeadline = Duration.seconds(15)

  private static func animation(_ animation: PluginAnimation) -> Animation {
    switch animation {
    case .default: .default
    case .linear(let duration): .linear(duration: duration)
    case .easeIn(let duration): .easeIn(duration: duration)
    case .easeOut(let duration): .easeOut(duration: duration)
    case .easeInOut(let duration): .easeInOut(duration: duration)
    case .spring(let response, let dampingFraction): .spring(response: response, dampingFraction: dampingFraction)
    }
  }
}
