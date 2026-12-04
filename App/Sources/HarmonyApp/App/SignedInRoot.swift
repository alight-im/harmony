import HarmonyCore
import HarmonyClient
import AlightUIOutsiderUI
import KwiftDB
import SwiftUI

/// The app for one signed-in account: opens its replica, runs the data layer
/// and shows the shell. The connection restarts when the server settings change.
struct SignedInRoot: View {
  let user: HarmonyUser
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  @State private var model: AppModel?
  @State private var openFailure: String?

  var body: some View {
    let endpoint = ServerEndpoint(settings)
    // The task owns the replica for this window. Attach it to a stable
    // container so replacing the loading view with the shell doesn't cancel it.
    ZStack {
      if let model {
        WorkspaceView(model: model, account: user.id)
          .id(ObjectIdentifier(model))
          #if os(iOS)
            .shakeToSendFeedback()
          #endif
          .environment(model)
          .onChange(of: model.preferences.preferences, initial: true) { _, preferences in
            guard let preferences, preferences.owner == user.id else { return }
            SavedAccountPicture.remember(preferences.avatar, for: user)
          }
          .tint(.primary)
      } else if let openFailure {
        Text(openFailure)
          .foregroundStyle(.secondary)
          .padding()
      } else {
        LocalOpeningProgress()
      }
    }
    .task(id: endpoint) {
      openFailure = nil
      var recoveredCorruption = false
      do {
        while !Task.isCancelled {
          let opened = try await AppModel.open(user: user, endpoint: endpoint, session: session)
          if Task.isCancelled {
            try await opened.close()
            return
          }
          model = opened
          let corruption = await opened.run()
          // A later run of this task, or another window, opens the same
          // replica; it waits until this one is closed.
          model = nil
          try await opened.close()
          try Task.checkCancellation()
          guard let corruption else {
            openFailure = "Harmony’s local data session ended unexpectedly."
            break
          }
          guard !recoveredCorruption else {
            openFailure = "Harmony's local data failed again after recovery: \(corruption)"
            break
          }
          // The replica is a cache: start it again and let it sync.
          recoveredCorruption = true
          try Replica.discardHarmony(in: AppModel.replicaDirectory(user: user.id))
        }
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled else { return }
        openFailure = "Harmony could not open its local data: \(error.localizedDescription)"
      }
    }
  }
}
