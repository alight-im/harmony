import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import SwiftUI
import WebKit

/// One approval loop per foreground window. Commands are consumed before they run.
struct AgentControls: ViewModifier {
  let browser: BrowserStore
  @Environment(\.scenePhase) private var phase
  @State private var response = AsyncStream.makeStream(of: Bool.self)

  @State private var login: SignInPage?
  @State private var consumed: [String: Int64] = [:]

  func body(content: Content) -> some View {
    content
      .sheet(item: Binding(get: { browser.request }, set: { _ in })) { request in
        NavigationStack {
          if let login {
            login
          } else {
          Form {
            Section("Request from") { Text(request.conversation ?? "Harmony CLI") }
            Section("Current space") { Text(browser.space?.name ?? "HarmonyAI") }
            if request.arguments.count > 1, let tab = browser.library.tabs[request.arguments[1]] {
              Section("Page") { Text(tab.url).textSelection(.enabled) }
            }
            if request.arguments.first == "signin" {
              Text("Open a separate sign-in page and choose a login with Password AutoFill. The agent can use your signed-in session when you return to the tab.")
            }
            Section("Browser command") {
              ForEach(request.arguments.indices, id: \.self) { i in
                Text(request.arguments[i]).font(.body.monospaced()).textSelection(.enabled)
              }
            }
            if request.arguments.first == "eval" {
              Text("Scripts can read and change this page, including private information. Approve only scripts you trust.")
            }
          }
          .navigationTitle("Allow Browser Action?")
          .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Deny") { decide(false) } }
            ToolbarItem(placement: .confirmationAction) {
              if request.arguments.first == "signin" {
                Button("Open Sign-In") { startLogin(request) }
              } else { Button("Allow Once") { decide(true) } }
            }
          }
          }
        }
        .interactiveDismissDisabled()
      }
      .onChange(of: phase) { _, value in
        if value != .active { browser.fullAccess = false }
      }
      .task(id: phase == .background) {
        guard phase != .background else {
          login = nil
          browser.personalSignIn = nil
          browser.fullAccess = false
          browser.request = nil
          return
        }
        do {
          for try await snapshot in browser.connection.appData(app: BrowserRequest.inbox(browser.window))
          where snapshot.isSynced {
            for row in snapshot.value {
              try Task.checkCancellation()
              try await receive(row)
            }
          }
        } catch { browser.report(error) }
      }
  }

  private func startLogin(_ request: BrowserRequest) {
    guard request.arguments.count == 2, let space = browser.space,
      let tab = browser.library.tabs[request.arguments[1]],
      let page = SignInPage(tab: tab, space: space, account: browser.account, finish: decide) else {
      decide(false)
      return
    }
    login = page
  }

  private func decide(_ accepted: Bool) {
    guard browser.request != nil else { return }
    login = nil
    browser.request = nil
    response.continuation.yield(accepted)
    response.continuation.finish()
  }

  private func receive(_ row: AppDataRecord) async throws {
    let request: BrowserRequest
    do {
      request = try BrowserRequest.read(row, window: browser.window, now: browser.minter.now())
    } catch {
      browser.report(error)
      try await browser.connection.deleteAppData(.init(app: row.app, key: row.dataKey))
      return
    }
    try await browser.connection.deleteAppData(.init(app: row.app, key: row.dataKey))
    let now = browser.minter.now()
    consumed = consumed.filter { $0.value > now }
    guard consumed.updateValue(request.expires, forKey: request.id) == nil else { return }
    let selected = browser.selection
    let profile = browser.space?.profile
    let target = request.arguments.dropFirst().first.flatMap { browser.library.tabs[$0] }
    let approved: Bool
    if browser.personalSignIn != nil { approved = false }
    else if !request.needsApproval(fullAccess: browser.fullAccess) { approved = true }
    else {
      response = AsyncStream.makeStream(of: Bool.self)
      browser.request = request
      let stream = response.stream
      let store = browser
      let remaining = max(0, request.expires - browser.minter.now())
      approved = await withTaskGroup(of: Bool.self) { group in
        group.addTask {
          for await decision in stream { return decision }
          return false
        }
        group.addTask {
          do { try await Task.sleep(for: .milliseconds(remaining)) }
          catch { await store.report(error) }
          return false
        }
        defer { group.cancelAll() }
        return await group.next() ?? false
      }
      browser.request = nil
      login = nil
    }
    try Task.checkCancellation()
    let result: Result<String, BrowserFailure>
    do {
      guard approved, phase == .active, browser.minter.now() < request.expires,
        selected == browser.selection, profile == browser.space?.profile,
        target?.url == target.flatMap({ browser.library.tabs[$0.id]?.url }),
        target?.placement == target.flatMap({ browser.library.tabs[$0.id]?.placement })
      else { throw BrowserFailure.approvalRefused }
      if request.arguments.first == "signin" {
        guard let target, let space = browser.space, target.placement.belongs(to: space) else {
          throw BrowserFailure.signInTargetChanged
        }
        browser.controller(target, in: space).reload()
        result = .success("User returned from sign-in.")
      } else {
        result = .success(try await browser.perform(request.arguments))
      }
    } catch let refusal as BrowserFailure {
      result = .failure(refusal)
    } catch {
      // Domain and code only: a page error's text can hold the page's address.
      let cause = error as NSError
      Logger(label: "harmony.browser")
        .warning("agent action failed", metadata: ["request": "\(request.id)", "error": "\(cause.domain) \(cause.code)"])
      result = .failure(Self.failure(for: error))
    }
    let finished = browser.minter.now()
    guard finished < request.expires else { return }
    try await browser.connection.saveAppData(request.answer(result, at: finished))
  }

  /// What the agent hears about a failed action. A script's own exception
  /// goes back to the agent that wrote the script; nothing else's text does.
  private static func failure(for error: any Error) -> BrowserFailure {
    guard let script = error as? WKError, script.code == .javaScriptExceptionOccurred,
          let exception = script.errorUserInfo["WKJavaScriptExceptionMessage"] as? String else { return .actionFailed }
    return .pageScriptFailed(exception)
  }
}

extension BrowserStore {
  /// Only the selected profile's visible tabs can be driven by ID.
  func perform(_ arguments: [String]) async throws -> String {
    guard let command = arguments.first else { throw BrowserFailure.missingCommand }
    let args = Array(arguments.dropFirst())
    if command == "profiles" {
      return library.profiles.values.map { "\($0.id)\t\($0.name)" }.sorted().joined(separator: "\n")
    }
    if command == "spaces" {
      return library.ordered.map { "\($0.id)\t\($0.profile)\t\($0.name)" }.joined(separator: "\n")
    }
    if command == "space", let id = args.first, library.spaces[id] != nil {
      switchSpace(.space(id))
      return id
    }
    guard let space else { throw BrowserFailure.noSpaceChosen }
    switch command {
    case "status":
      return "\(space.id)\t\(space.profile)\t\(current(space)?.id ?? "")\t\(library.retention.rawValue)\t\(fullAccess ? "full" : "guard")"
    case "new-profile":
      guard let name = args.first, !name.isEmpty else { throw BrowserFailure.noProfileName }
      let profile = BrowserEntry.Profile(id: minter.id(), name: name)
      save(.profile(profile))
      var changed = space
      changed.profile = profile.id
      save(.space(changed))
      return profile.id
    case "profile":
      guard let id = args.first, library.profiles[id] != nil else { throw BrowserFailure.noProfileChosen }
      var changed = space
      changed.profile = id
      save(.space(changed))
      return id
    case "edit-space":
      guard let name = args.first, !name.isEmpty else { throw BrowserFailure.noSpaceName }
      var changed = space
      changed.name = name
      if args.count == 2 { changed.icon = args[1] }
      save(.space(changed))
      return changed.id
    case "move-space":
      guard let direction = args.first, ["left", "right"].contains(direction) else {
        throw BrowserFailure.noDirectionChosen
      }
      let changes = BrowserStripItem.space(space.id).reordered(in: library, by: direction == "left" ? -1 : 1)
      for change in changes { save(.space(change)) }
      return space.id
    case "folders":
      return library.folders.values.filter { $0.space == space.id }
        .map { "\($0.id)\t\($0.parent ?? "")\t\($0.name)" }.sorted().joined(separator: "\n")
    case "new-folder":
      guard let name = args.first, !name.isEmpty else { throw BrowserFailure.noFolderName }
      let parent = args.dropFirst().first
      if let parent, library.folders[parent]?.space != space.id { throw BrowserFailure.folderOutsideSpace }
      let folder = BrowserEntry.Folder(id: minter.id(), space: space.id, parent: parent, name: name)
      save(.folder(folder))
      return folder.id
    case "tabs":
      return library.visible(in: space).map { "\($0.id)\t\($0.title)\t\($0.url)" }.joined(separator: "\n")
    case "open":
      guard let input = args.first, let url = BrowserAddress.resolve(input), !BrowserAddress.internalPage(url)
      else { throw BrowserFailure.noAddressOrSearch }
      return open(url, in: space)
    case "archive":
      for try await snapshot in connection.browserArchive(after: args.first) where snapshot.isSynced {
        return try snapshot.value.compactMap { row -> String? in
          guard case .tab(let tab) = try BrowserEntry(row: row) else { return nil }
          return "\(row.dataKey)\t\(tab.title)\t\(tab.url)"
        }.joined(separator: "\n")
      }
      throw CancellationError()
    case "restore":
      guard let key = args.first, try await connection.changeBrowser(.restore(key: key, at: minter.now()))
      else { throw BrowserFailure.archivedTabGone }
      return key
    case "retention":
      guard let input = args.first, let hours = Int(input), let policy = BrowserEntry.Retention(rawValue: hours)
      else { throw BrowserFailure.noRetentionHours }
      save(.retention(policy))
      return input
    case "new-space":
      guard let name = args.first, !name.isEmpty else { throw BrowserFailure.noSpaceName }
      newSpace(name: name, profile: space.profile, icon: "safari")
      return self.space?.id ?? name
    default: break
    }
    guard let id = args.first, var tab = library.tabs[id], tab.placement.belongs(to: space) else {
      throw BrowserFailure.tabOutsideSpace
    }
    switch command {
    case "select": select(tab, in: space)
    case "close": close(tab)
    case "pin", "favorite", "today":
      if command == "pin" {
        let folder = args.dropFirst().first
        if let folder, library.folders[folder]?.space != space.id { throw BrowserFailure.folderOutsideSpace }
        tab.placement = .pinned(space: space.id, folder: folder)
      }
      if command == "favorite" { tab.placement = .favorite(profile: space.profile) }
      if command == "today" { tab.placement = .today(space: space.id) }
      tab.active = minter.now()
      save(.tab(tab))
    case "navigate":
      guard args.count == 2, let value = BrowserAddress.resolve(args[1]), !BrowserAddress.internalPage(value)
      else { throw BrowserFailure.noWebAddress }
      navigate(id, to: value)
    case "back", "forward", "reload", "eval":
      guard !BrowserAddress.internalPage(tab.url) else { throw BrowserFailure.notAWebPage }
      let renderer = controller(tab, in: space)
      switch command {
      case "back": renderer.goBack()
      case "forward": renderer.goForward()
      case "reload": renderer.reload()
      default:
        guard args.count == 2, renderer.address == tab.url, !renderer.isLoading else {
          throw BrowserFailure.pageStillLoading
        }
        return try await renderer.evaluate(args[1])
      }
    default: throw BrowserFailure.unknownCommand
    }
    return id
  }
}
