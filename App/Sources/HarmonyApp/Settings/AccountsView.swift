import SwiftUI

/// Every account signed in on this device. Tapping one switches to it.
struct AccountsView: View {
  @Environment(SessionManager.self) private var sessions
  @State private var addingAccount = false
  @State private var switchRequest: SwitchRequest?
  @State private var signOutRequest: SwitchRequest?
  @State private var error: String?

  /// A pending account action, performed by `.task(id:)`.
  private struct SwitchRequest: Hashable {
    let serial = UUID()
    let sessionId: String
  }

  var body: some View {
    SettingsPage {
      SettingsCard(footer: error) {
        ForEach(sessions.accounts, id: \.id) { account in
          Button {
            guard account.sessionId != sessions.activeSessionId else { return }
            switchRequest = SwitchRequest(sessionId: account.sessionId)
          } label: {
            AccountRow(user: account.user) { trailing(for: account) }
          }
          .foregroundStyle(.primary)
        }
      }
    }
    .navigationTitle("Accounts")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Add account", systemImage: "plus") { addingAccount = true }
      }
    }
    .sheet(isPresented: $addingAccount) { SignInView(closable: true) }
    .task(id: switchRequest) {
      guard let switchRequest else { return }
      do { try await sessions.switchTo(sessionId: switchRequest.sessionId) } catch {
        self.error = error.localizedDescription
      }
    }
    .task(id: signOutRequest) {
      guard let signOutRequest else { return }
      do { try await sessions.signOut(sessionId: signOutRequest.sessionId) } catch {
        self.error = error.localizedDescription
      }
    }
  }

  @ViewBuilder
  private func trailing(for account: SignedInAccount) -> some View {
    if account.sessionId == sessions.activeSessionId {
      Image(systemName: "checkmark")
        .font(.body.weight(.semibold))
        .foregroundStyle(.tint)
    } else {
      Menu {
        Button("Sign out", role: .destructive) {
          signOutRequest = SwitchRequest(sessionId: account.sessionId)
        }
      } label: {
        Image(systemName: "ellipsis")
          .foregroundStyle(.secondary)
      }
    }
  }
}
