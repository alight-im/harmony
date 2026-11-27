import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// `HSR.pages`' XML calls, `HSR.hooks` and `HSR.runs` for a script or an App
/// plugin on this computer, done with the owner's functions through the
/// computer's connection (docs/PAGES.md, Operations; PLUGIN_ARCHITECTURE.md,
/// Hooks and delayed runs). Payloads are the HSR ABI's JSON.
struct HSRSchedulerOperations: Sendable {
  let connection: HarmonyConnection
  /// The App whose plugin calls; empty for a script.
  let appID: String

  /// Whether `operation` is one of these.
  static func handles(_ operation: String) -> Bool {
    ["pages.outline", "pages.read", "pages.create", "pages.update"].contains(operation)
      || operation.hasPrefix("hooks.") || operation.hasPrefix("runs.")
  }

  /// Runs `operation` and answers its result's JSON.
  func perform(_ operation: String, payload: Data) async throws -> Data {
    let app = appID.isEmpty ? nil : appID
    switch operation {
    case "pages.outline":
      return try JSONEncoder().encode(PageXML.outline(of: try await pages()))

    case "pages.read":
      let id = try JSONDecoder().decode(HSRPageID.self, from: payload).id
      let all = try await pages()
      guard let page = all.first(where: { $0.page == id }) else { throw HSRSchedulerOperationError.noPage(id) }
      return try JSONEncoder().encode(PageXML.document(for: page))

    case "pages.create":
      let draft = try PageXML.draft(from: try JSONDecoder().decode(HSRPageXML.self, from: payload).xml)
      let all = try await pages()
      let id = draft.id ?? UUID().uuidString.lowercased()
      guard !all.contains(where: { $0.page == id }) else { throw HSRSchedulerOperationError.pageExists(id) }
      let order = draft.order ?? ((all.filter { $0.parent == draft.parent }.map(\.order).max() ?? 0) + 1)
      let page = try await connection.writePage(PageSave(
        page: id, parent: draft.parent, title: draft.title, icon: draft.icon, section: draft.section,
        blocks: draft.blocks, order: order, project: draft.project, app: app, at: TunnelAgent.now()))
      return try JSONEncoder().encode(page.page)

    case "pages.update":
      let draft = try PageXML.draft(from: try JSONDecoder().decode(HSRPageXML.self, from: payload).xml)
      guard let id = draft.id else { throw HSRSchedulerOperationError.missingID }
      guard let existing = try await pages().first(where: { $0.page == id }) else {
        throw HSRSchedulerOperationError.noPage(id)
      }
      let page = try await connection.writePage(PageSave(
        page: id, parent: draft.parent, title: draft.title, icon: draft.icon, section: draft.section,
        blocks: draft.blocks, order: draft.order ?? existing.order, project: draft.project,
        expectedVersion: draft.version, app: app, at: TunnelAgent.now()))
      return try JSONEncoder().encode(page.version)

    case "hooks.save":
      let hook = try JSONDecoder().decode(HSRHook.self, from: payload)
      guard let event = PluginHookEvent(rawValue: hook.event) else { throw HSRSchedulerOperationError.unknownEvent(hook.event) }
      try await connection.savePluginHook(PluginHookSave(
        app: appID, hook: hook.hook, event: event, operation: hook.operation, page: hook.page, at: TunnelAgent.now()))
      return try JSONEncoder().encode(true)

    case "hooks.list":
      let hooks = try await synced(connection.pluginHooks(app: appID))
      return try JSONEncoder().encode(hooks.map {
        HSRHook(hook: $0.hook, event: $0.event.rawValue, operation: $0.operation, page: $0.page)
      })

    case "hooks.delete":
      let hook = try JSONDecoder().decode(HSRHookID.self, from: payload)
      try await connection.deletePluginHook(PluginHookTarget(app: appID, hook: hook.hook))
      return try JSONEncoder().encode(true)

    case "runs.schedule":
      let run = try JSONDecoder().decode(HSRRunSchedule.self, from: payload)
      try await connection.schedulePluginRun(PluginRunSchedule(
        timer: run.timer, app: appID, operation: run.operation, delay: run.delay, payload: run.payload,
        at: TunnelAgent.now()))
      return try JSONEncoder().encode(true)

    case "runs.cancel":
      let timer = try JSONDecoder().decode(HSRTimerID.self, from: payload)
      return try JSONEncoder().encode(try await connection.cancelPluginRun(PluginRunCancel(app: appID, timer: timer.timer)))

    case "runs.list":
      let timers = try await synced(connection.timers(app: appID)).filter { $0.state == .active }
      return try JSONEncoder().encode(timers.map {
        HSRTimer(timer: $0.timer, operation: $0.operation ?? "", due: $0.nextRun)
      })

    default:
      throw HSRSchedulerOperationError.unsupported(operation)
    }
  }

  private func pages() async throws -> [PageRecord] { try await synced(connection.pages()) }

  /// The query's value once the server has confirmed it.
  private func synced<Value: Decodable & Sendable>(_ query: LiveQuery<Value>) async throws -> Value {
    for try await snapshot in query where snapshot.isSynced { return snapshot.value }
    throw HSRSchedulerOperationError.queryEnded
  }
}

/// Why a page, hook or run call failed.
enum HSRSchedulerOperationError: Error, Sendable, LocalizedError {
  case noPage(String)
  case pageExists(String)
  case missingID
  case unknownEvent(String)
  case unsupported(String)
  case queryEnded

  var errorDescription: String? {
    switch self {
    case .noPage(let id): "There is no page \(id)."
    case .pageExists(let id): "A page \(id) already exists; update it instead."
    case .missingID: "The page XML needs the id of the page to update."
    case .unknownEvent(let event): "There is no hook event \(event); the events are page.updated."
    case .unsupported(let operation): "The HSR operation is not supported: \(operation)."
    case .queryEnded: "The KwiftDB query ended before returning a value."
    }
  }
}
