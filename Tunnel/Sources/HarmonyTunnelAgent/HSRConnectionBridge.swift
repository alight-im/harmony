import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// Synchronous adapter for HSR's WebAssembly host ABI. The replica connection
/// stays async; a single bounded wait bridges it to Wasmtime's sync import.
struct HSRConnectionBridge: Sendable {
  let connection: HarmonyConnection
  let timeoutSeconds: Int64
  let cancellation: HSRCancellationToken
  /// The conversation the script works for: whose sub-agents `HSR.agents`
  /// reaches; nil for a call that has none.
  var conversation: String? = nil
  let workFolder: URL
  let hasFolder: Bool

  func call(appID: String, operation: String, payload: Data) throws -> Data {
    let reply = HSRBlockingReply()
    let conversation = conversation
    let task = Task.detached { [connection] in
      do {
        #if canImport(ACSSDK)
          if appID == "acs", operation.hasPrefix("acs.") {
            if !hasFolder && ["acs.files.upload", "acs.files.download", "acs.apply"].contains(operation) {
              throw HSRCapabilityError.processNotAllowed
            }
            guard let standing = try await connection.account().first(where: { $0.isSynced }),
                  let owner = standing.value.owner else { throw HSRCapabilityError.pluginUnavailable("acs") }
            try Task.checkCancellation()
            let host = try ACSOperations.host(workFolder: workFolder, owner: owner)
            reply.complete(.success(try await host.perform(operation, payload: payload)))
            return
          }
        #endif
        if operation == "bots.perform" {
          guard appID.isEmpty, let conversation, !conversation.isEmpty else { throw HSRCapabilityError.appDataUnavailable }
          let host = BotOperations(connection: connection)
          reply.complete(.success(try await host.perform(payload, from: conversation)))
          return
        }
        if operation == "cloud.perform" {
          guard appID.isEmpty else { throw HSRCapabilityError.appDataUnavailable }
          reply.complete(.success(try await CloudOperations(connection: connection).perform(payload)))
          return
        }
        if HSRSchedulerOperations.handles(operation) {
          reply.complete(.success(try await HSRSchedulerOperations(connection: connection, appID: appID)
            .perform(operation, payload: payload)))
          return
        }
        if operation.hasPrefix("reviews.") || operation.hasPrefix("serviceHooks.") {
          reply.complete(.success(try await ReviewOperations(connection: connection).perform(operation, payload: payload)))
          return
        }
        if operation.hasPrefix("librarian.") {
          reply.complete(.success(try await LibrarianOperations(connection: connection, conversation: conversation)
            .perform(operation, payload: payload)))
          return
        }
        if operation == "browser.run" {
          let arguments = try HSRWire.decode([String].self, from: payload)
          guard let window = arguments.first, let conversation else { throw SubagentError.noConversation }
          let value = try await connection.browser(window: window, arguments: Array(arguments.dropFirst()), conversation: conversation)
          reply.complete(.success(try HSRWire.encode(value)))
          return
        }
        if operation.hasPrefix("agents.") || operation == "models.list" {
          reply.complete(.success(try await SubagentOperations(connection: connection, conversation: conversation)
            .perform(operation, payload: payload)))
          return
        }
        reply.complete(.success(try await Self.perform(
          appID: appID, operation: operation, payload: payload, connection: connection)))
      } catch {
        reply.complete(.failure(.upstream(error.localizedDescription)))
      }
    }
    do { return try reply.wait(seconds: timeoutSeconds, cancellation: cancellation) }
    catch {
      task.cancel()
      throw error
    }
  }

  /// Forwards one HSR host request to another machine and waits for its HSR
  /// answer (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  func relay(machine: String, request: Data, conversation: String?) throws -> Data {
    let reply = HSRBlockingReply()
    let timeout = timeoutSeconds
    let task = Task.detached { [connection] in
      do {
        reply.complete(.success(try await connection.relayToMachine(
          machine, request: request, conversation: conversation, timeout: timeout, now: TunnelAgent.now)))
      } catch {
        reply.complete(.failure(.upstream(error.localizedDescription)))
      }
    }
    do { return try reply.wait(seconds: timeoutSeconds + 60, cancellation: cancellation) }
    catch {
      task.cancel()
      throw error
    }
  }

  private static func perform(
    appID: String, operation: String, payload: Data, connection: HarmonyConnection
  ) async throws -> Data {
    switch operation {
    case "settings.navigationLayout", "settings.setNavigationLayout":
      guard appID.isEmpty else { throw HSRCapabilityError.appDataUnavailable }
      let current = try await Self.preferences(connection)
      if operation == "settings.navigationLayout" {
        return try HSRWire.encode(current.navigationLayout ?? NavigationLayout(order: [], pins: []))
      }
      var save = PreferencesSave(keeping: current, at: TunnelAgent.now())
      save.navigationLayout = try HSRWire.decode(NavigationLayout.self, from: payload)
      try await connection.savePreferences(save)
      return try HSRWire.encode(true)

    case "settings.autoSyncWorkspaces":
      let preferences = try await Self.preferences(connection)
      return try HSRWire.encode(preferences.autoSyncWorkspaces ?? false)

    case "settings.setAutoSyncWorkspaces":
      let enabled = try HSRWire.decode(Bool.self, from: payload)
      let current = try await Self.preferences(connection)
      var save = PreferencesSave(keeping: current, at: TunnelAgent.now())
      save.autoSyncWorkspaces = enabled
      try await connection.savePreferences(save)
      return try HSRWire.encode(true)

    case "appData.read":
      guard !appID.isEmpty else { throw HSRConnectionBridgeError.appIDMissing }
      let request = try HSRWire.decode(HSRAppDataReadRequest.self, from: payload)
      for try await snapshot in connection.appData(app: appID) {
        if let value = snapshot.value.first(where: { $0.dataKey == request.key }) {
          return try HSRWire.encode(Optional(value.value))
        }
        if snapshot.isSynced { return try HSRWire.encode(Optional<Data>.none) }
      }
      throw HSRConnectionBridgeError.queryEnded

    case "appData.save":
      guard !appID.isEmpty else { throw HSRConnectionBridgeError.appIDMissing }
      let request = try HSRWire.decode(HSRAppDataSaveRequest.self, from: payload)
      try await connection.saveAppData(AppDataSave(
        app: appID, key: request.key, value: request.value, at: request.updated))
      return try HSRWire.encode(true)

    case "appData.delete":
      guard !appID.isEmpty else { throw HSRConnectionBridgeError.appIDMissing }
      let request = try HSRWire.decode(HSRAppDataReadRequest.self, from: payload)
      try await connection.deleteAppData(AppDataTarget(app: appID, key: request.key))
      return try HSRWire.encode(true)

    case "pages.list":
      for try await snapshot in connection.pages() {
        let pages = snapshot.value.map { page in
          HSRPage(
            id: page.page, parent: page.parent, title: page.title, icon: page.icon,
            section: page.section, order: page.order,
            project: page.project, version: page.version, created: page.created, updated: page.updated)
        }
        return try HSRWire.encode(pages)
      }
      throw HSRConnectionBridgeError.queryEnded

    case "pages.save":
      let page = try HSRWire.decode(HSRPage.self, from: payload)
      let existing = try await Self.page(page.id, connection: connection)
      try await connection.savePage(PageSave(
        page: page.id, parent: page.parent, title: page.title, icon: page.icon,
        section: page.section, blocks: existing?.blocks ?? [], order: page.order,
        project: page.project, expectedVersion: page.version, app: appID.isEmpty ? nil : appID, at: page.updated))
      return try HSRWire.encode(true)

    case "pages.delete":
      let page = try HSRWire.decode(HSRPageID.self, from: payload)
      try await connection.deletePage(PageTarget(page: page.id, app: appID.isEmpty ? nil : appID, at: TunnelAgent.now()))
      return try HSRWire.encode(true)

    default:
      throw HSRConnectionBridgeError.unsupportedOperation(operation)
    }
  }

  /// The first preferences the server confirms.
  private static func preferences(_ connection: HarmonyConnection) async throws -> PreferencesRecord {
    for try await snapshot in connection.preferences() where snapshot.isSynced { return snapshot.value }
    throw HSRConnectionBridgeError.queryEnded
  }

  /// The page `id` as the replica holds it once synced, or nil.
  static func page(_ id: String, connection: HarmonyConnection) async throws -> PageRecord? {
    for try await snapshot in connection.pages() where snapshot.isSynced {
      return snapshot.value.first { $0.page == id }
    }
    throw HSRConnectionBridgeError.queryEnded
  }
}

private final class HSRBlockingReply: @unchecked Sendable {
  private let semaphore = DispatchSemaphore(value: 0)
  private let lock = NSLock()
  private var result: Result<Data, HSRConnectionBridgeError>?

  func complete(_ result: Result<Data, HSRConnectionBridgeError>) {
    lock.lock()
    self.result = result
    lock.unlock()
    semaphore.signal()
  }

  func wait(seconds: Int64, cancellation: HSRCancellationToken) throws -> Data {
    let bounded = min(seconds, 30)
    let deadline = ContinuousClock().now + .seconds(bounded)
    var completed = false
    while ContinuousClock().now < deadline {
      if cancellation.isCancelled { throw HSRConnectionBridgeError.cancelled }
      if semaphore.wait(timeout: .now() + .milliseconds(100)) == .success {
        completed = true
        break
      }
    }
    if cancellation.isCancelled { throw HSRConnectionBridgeError.cancelled }
    guard completed else { throw HSRConnectionBridgeError.timedOut(bounded) }
    lock.lock()
    let result = self.result
    lock.unlock()
    guard let result else { throw HSRConnectionBridgeError.queryEnded }
    return try result.get()
  }
}

private enum HSRConnectionBridgeError: Error, Sendable, LocalizedError {
  case appIDMissing
  case queryEnded
  case timedOut(Int64)
  case cancelled
  case unsupportedOperation(String)
  case upstream(String)

  var errorDescription: String? {
    switch self {
    case .appIDMissing: "This operation requires an App plugin context."
    case .queryEnded: "The KwiftDB query ended before returning a value."
    case .timedOut(let seconds): "The KwiftDB operation exceeded its \(seconds)-second time limit."
    case .cancelled: "The HSR operation was cancelled."
    case .unsupportedOperation(let operation): "The HSR KwiftDB operation is not supported: \(operation)."
    case .upstream(let message): message
    }
  }
}
