import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Everything a developer needs to inspect and bend the app: the endpoint and
/// ids, the owner's plan, limits and entitlements, server state, and tools.
///
/// The endpoint, ids and diagnostics are real. Plan, limits, entitlements,
/// server runs, turn timing, the test error and the cache wipe have no source
/// in `HarmonyClient`, so they show their original rows disabled.
struct DeveloperSettingsView: View {
  @Environment(AppModel.self) private var app
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  @State private var token: String?
  @State private var tokenFailure: String?
  @State private var turnTiming = false
  @State private var accountChangeFailure: String?
  @State private var recordingChangeFailure: String?
  @AppStorage("developer.diagnostics") private var diagnostics = false
  @AppStorage(ConnectionBanner.statusKey) private var showConnectionBanners = false
  @AppStorage(AddMenuStyle.nativeKey) private var nativeAddMenu = false

  /// How many entitlements are forced on or off.
  private var overrideCount: Int {
    guard let account = app.account else { return 0 }
    return account.grants.count + account.revokes.count
  }

  var body: some View {
    AlightSettingsPage {
      DevSection {
        DevNavRow(title: "Endpoint", detail: "\(settings.serverHost):\(settings.serverPort)") {
          ServerSettingsView()
        }
      }
      idSection
      planSection
      DevSection(title: "Remote configuration") {
        DevNavRow(title: "Entitlement overrides", value: overrideCount == 0 ? nil : "\(overrideCount)") {
          DeveloperEntitlementsView()
        }
      }
      exportSection
      DevSection(title: "Server") {
        DevValueRow(title: "Active runs", value: "—")
        DevButtonRow(title: "Refresh") {}
          .disabled(true)
      }
      toolsSection
      if diagnostics {
        diagnosticsSection
      }
      DevSection(title: "Persistence") {
        DevButtonRow(title: "Wipe local cache", role: .destructive) {}
          .disabled(true)
      }
      DevSection(title: "App") {
        DevValueRow(title: "Version", value: Self.info("CFBundleShortVersionString"))
        DevValueRow(title: "Build", value: Self.info("CFBundleVersion"))
        DevValueRow(title: "Environment", value: Self.environment)
      }
    }
    .navigationTitle("Developer")
    .errorBanner(recordingChangeFailure.map { "Couldn't change context export: \($0)" })
    .errorBanner(app.recordingFailure.map { "Couldn't follow context export: \($0)" })
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task {
      do {
        token = try await session.token(for: app.user)
      } catch {
        tokenFailure = explain(error)
      }
    }
  }

  private var idSection: some View {
    DevSection(title: "Account & IDs") {
      DevCopyRow(title: "User ID", value: session.userId ?? "—")
      DevCopyRow(
        title: "Session token", value: tokenFailure.map { "Couldn't read it: \($0)" } ?? masked(token),
        copyText: token ?? "")
      if case .conversation(let id, _) = app.route {
        DevCopyRow(title: "Conversation ID", value: id)
      }
    }
  }

  private var planSection: some View {
    DevSection(
      title: "Plan & limits",
      footer: accountChangeFailure.map { "Couldn't change it: \($0)" }
        ?? "Your plan's limits don't stop you unless enforced. Switching plans keeps the usage so far."
    ) {
      DevRow(title: "Plan") {
        Menu {
          ForEach(app.account?.plans ?? []) { choice in
            Button {
              changeAccount { try await app.connection.choosePlan(choice.plan) }
            } label: {
              if choice.plan == app.account?.plan { Label(choice.name, systemImage: "checkmark") } else { Text(choice.name) }
            }
          }
        } label: {
          Label(app.account?.planName ?? "—", systemImage: "chevron.up.chevron.down")
            .labelStyle(TrailingIconLabelStyle())
        }
        .disabled(app.account?.isOwner != true)
      }
      DevToggleRow(title: "Enforce my limits", isOn: enforceBinding)
        .disabled(app.account?.isOwner != true)
      DevNavRow(title: "Usage", detail: "Where your windows stand") {
        DeveloperUsageView()
      }
    }
  }

  private var enforceBinding: Binding<Bool> {
    Binding(
      get: { app.account?.enforce ?? false },
      set: { enforce in changeAccount { try await app.connection.setEnforcesLimits(enforce) } })
  }

  /// Runs an owner change to the account; the synced account shows the
  /// result, a failure shows under the section.
  private func changeAccount(_ change: @escaping @MainActor () async throws -> Void) {
    Task {
      do {
        try await change()
        accountChangeFailure = nil
      } catch {
        accountChangeFailure = explain(error)
      }
    }
  }

  /// Context export (docs/DATA.md): recording every model request out as
  /// Markdown on the server, for accounts entitled to it.
  private var exportSection: some View {
    DevSection(
      title: "Context export",
      footer: recordingFooter
    ) {
      DevToggleRow(
        title: "Record requests",
        detail: "Every request a reply sends to a provider, as Markdown files on the server",
        isOn: recordingBinding
      )
      .disabled(!entitledToExport)
      if let session = app.recording?.session, app.recording?.recording == true {
        DevCopyRow(title: "Session", value: session)
      }
    }
  }

  private var entitledToExport: Bool {
    app.account?.allows(.contextExport) ?? false
  }

  private var recordingFooter: String {
    if !entitledToExport { return "Your plan doesn't include context export." }
    if app.recording?.recording == true {
      return "Recording. Files land in the server's exports directory, under your account and this session."
    }
    return "While recording, every model request of your replies, reasoning included, is written out as Markdown on the server."
  }

  private var recordingBinding: Binding<Bool> {
    Binding(
      get: { app.recording?.recording ?? false },
      set: { recording in
        Task {
          do {
            if recording {
              _ = try await app.connection.startRecording()
            } else {
              try await app.connection.stopRecording()
            }
            recordingChangeFailure = nil
          } catch {
            recordingChangeFailure = explain(error)
          }
        }
      })
  }

  private var toolsSection: some View {
    DevSection(title: "Tools") {
      DevToggleRow(
        title: "Log turn timing", detail: "Each reply's timing goes to the server log", isOn: $turnTiming
      )
      .disabled(true)
      DevButtonRow(title: "Log test error") {}
        .disabled(true)
      DevToggleRow(title: "Diagnostics", isOn: $diagnostics)
      DevToggleRow(title: "Sync and Connection Banners", isOn: $showConnectionBanners)
      DevToggleRow(
        title: "Native + menu", detail: "iOS's own menu instead of Harmony's card", isOn: $nativeAddMenu)
    }
  }

  /// The app's state as it stands, for chasing a bug.
  private var diagnosticsSection: some View {
    DevSection(title: "Diagnostics") {
      DevValueRow(title: "Signed in", value: session.userId != nil ? "Yes" : "No")
      DevValueRow(title: "Conversations synced", value: app.list.isSynced ? "Yes" : "No")
      DevValueRow(title: "Conversations", value: "\(conversationCount)")
      ForEach(errors, id: \.0) { name, message in
        DevRow(title: name, detail: message)
      }
    }
  }

  private var conversationCount: Int { app.list.conversations.count }

  private var errors: [(String, String)] {
    [
      ("Conversations error", app.list.failure), ("Preferences error", app.preferences.failure),
      ("Models error", app.catalog.failure),
    ]
    .compactMap { name, failure in failure.map { (name, String(describing: $0)) } }
  }

  private func masked(_ token: String?) -> String {
    guard let token, token.count > 12 else { return token == nil ? "Not signed in" : "••••" }
    return String(token.prefix(12)) + String(repeating: "•", count: 12)
  }

  private static var environment: String {
    #if DEBUG
      "debug"
    #else
      "release"
    #endif
  }

  private static func info(_ key: String) -> String {
    Bundle.main.infoDictionary?[key] as? String ?? "—"
  }
}
