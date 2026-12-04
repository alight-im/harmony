import AlightUIOutsiderUI
import AuthenticationServices
import HarmonyClient
import HarmonyCore
import SwiftUI
import _AuthenticationServices_SwiftUI

/// The account's model logins (docs/DATA.md): linked subscriptions and API
/// keys for each provider in rotation order, adding another,
/// removing and reordering them, and whether a conversation stays on the
/// login it started on.
struct ModelLoginsView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.webAuthenticationSession) private var webAuthenticationSession
  @State private var orderedLogins: [ModelLogin]?
  /// The computer whose logins the page shows and adds to: a machine's
  /// device id, or nil for Cloud. Each login is held by one computer and
  /// used only there (docs/DATA.md, Model logins).
  @State private var computer: String?
  /// The device that holds the logins of ``computer``; nil while Cloud has
  /// never started.
  private var holder: String? { computer ?? app.tunnelDevices.cloud?.device }
  private var logins: [ModelLogin] {
    (orderedLogins ?? app.modelLogins).filter { login in
      // A login from before holders serves the first machine that uses it.
      computer == nil ? (holder != nil && login.holder == holder) : (login.holder == computer || login.holder == nil)
    }
  }
  @State private var signingIn: ModelLoginProvider?
  @Environment(\.showBanner) private var showBanner
  @State private var change: ModelLoginChange?
  @State private var showAddLogin = false
  @State private var queuedSignIn: ModelLoginProvider?

  var body: some View {
    AlightSettingsPage {
      AlightSettingsSection(footer: computerFooter) {
        Picker("Computer", selection: $computer) {
          Text("Cloud").tag(String?.none)
          ForEach(app.tunnelDevices.machines) { device in
            Text(device.name).tag(Optional(device.device))
          }
        }
        if computer == nil, app.tunnelDevices.cloud == nil {
          Button("Start Cloud") { startCloud() }
        }
      }
      ForEach(linkedProviders) { provider in
        section(for: provider)
      }
      AlightSettingsSection(footer: pageFooter) {}
    }
    .navigationTitle("Model logins")
    .toolbar {
      #if os(iOS)
        ToolbarItemGroup(placement: .primaryAction) {
          EditButton()
          addLoginButton
        }
      #else
        ToolbarItem(placement: .primaryAction) { addLoginButton }
      #endif
    }
    .sheet(isPresented: $showAddLogin, onDismiss: resumeQueuedSignIn) {
      AddModelLoginSheet(
        onSignIn: { queuedSignIn = $0 },
        onSaveKey: { key in
          var key = key
          key.device = holder
          try await app.connection.addModelLoginKey(key)
        })
    }
    .onChange(of: app.modelLogins) { orderedLogins = nil }
    .errorBanner(app.modelLoginsFailure)
    .task(id: signingIn) {
      guard let provider = signingIn else { return }
      do {
        try await ModelLoginSignIn(
          connection: app.connection, minter: app.minter, session: webAuthenticationSession
        )
        .run(provider, for: holder)
      } catch is CancellationError {
        // The person closed the sign-in, which is no failure to show.
        signingIn = nil
        return
      } catch {
        showBanner(.error("Couldn't link the login: \(error.localizedDescription)"))
      }
      signingIn = nil
    }
    .task(id: change) {
      guard let change else { return }
      do {
        switch change.kind {
        case .remove(let login):
          try await app.connection.deleteModelLogin(ModelLoginTarget(login: login))
        case .order(let ids):
          try await app.connection.orderModelLogins(ModelLoginOrder(logins: ids))
        case .keepConversations(let keeps, let provider):
          await app.preferences.setKeepsConversations(keeps, on: provider)
        }
      } catch is CancellationError {
        return  // The change was replaced by another, which runs in its own task.
      } catch {
        orderedLogins = nil
        showBanner(.error("Couldn't update the logins: \(error.localizedDescription)"))
      }
    }
  }

  private func section(for provider: ModelLoginProvider) -> some View {
    let linked = logins.filter { $0.provider == provider }
    return AlightSettingsSection(provider.title) {
      ForEach(linked) { login in
        ModelLoginRow(login: login)
      }
      .onDelete { offsets in
        guard let index = offsets.first else { return }
        change = ModelLoginChange(.remove(linked[index].login))
      }
      .onMove { offsets, destination in
        var ids = linked.map(\.login)
        ids.move(fromOffsets: offsets, toOffset: destination)
        reorder(provider, to: ids)
      }

      if linked.count > 1 {
        Toggle("Keep each conversation on one login", isOn: keepsConversations(on: provider))
      }
    }
  }

  private func keepsConversations(on provider: ModelLoginProvider) -> Binding<Bool> {
    Binding(
      get: {
        app.preferences.preferences?.keepsConversations(on: provider)
          ?? provider.keepsConversationsByDefault
      },
      set: { change = ModelLoginChange(.keepConversations($0, provider)) })
  }

  /// Shows the new order at once, then saves it.
  private func reorder(_ provider: ModelLoginProvider, to ids: [String]) {
    let moved = ids.compactMap { id in logins.first { $0.login == id } }
    orderedLogins = logins.filter { $0.provider != provider } + moved
    change = ModelLoginChange(.order(ids))
  }

  /// The providers with at least one login, in the providers' order; the
  /// others are added with +.
  private var linkedProviders: [ModelLoginProvider] {
    ModelLoginProvider.allCases.filter { provider in logins.contains { $0.provider == provider } }
  }

  /// What the computer choice means, said once above the logins.
  private var computerFooter: String {
    if computer == nil, app.tunnelDevices.cloud == nil {
      return "Cloud signs in to providers itself. Start Cloud, then add its logins with +."
    }
    return "A login belongs to the computer that signed in: conversations on \(computer.flatMap(app.tunnelDevices.device)?.name ?? "Cloud") use only these."
  }

  /// Asks the server to make the person's Cloud, so its logins can be added.
  private func startCloud() {
    Task {
      do {
        try await app.connection.setCloud(.running)
      } catch {
        showBanner(.error("Couldn't start Cloud: \(error.localizedDescription)"))
      }
    }
  }

  /// Said once for the whole page, not under every provider.
  private var pageFooter: String {
    if logins.isEmpty { return "Use + to connect a provider and enable its models." }
    return "Requests use a provider's first login and move to the next when it runs out of usage "
      + "or is rate limited. Link more with +; tap Edit to reorder."
  }

  private var addLoginButton: some View {
    Button {
      showAddLogin = true
    } label: {
      Image(systemName: "plus")
    }
    // A login needs the computer that will hold it.
    .disabled(holder == nil)
    .accessibilityLabel("Add model login")
    .disabled(signingIn != nil)
  }

  private func resumeQueuedSignIn() {
    guard let provider = queuedSignIn else { return }
    queuedSignIn = nil
    signingIn = provider
  }
}
