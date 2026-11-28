import HarmonyClient
import HarmonyUI
import SwiftUI

/// A small pill at the top of the main surface that says when the app is
/// offline, reconnecting or catching up with the server, and shows the last
/// failure of the conversation list with a way to dismiss it (HarmonyUI's
/// ``StatusBanner`` over the app's connection).
struct ConnectionBanner: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    StatusBanner(
      status: ConnectionStatus.make(for: model.connectionState, isSynced: model.list.isSynced),
      failure: model.list.failure.map(Self.message(for:)),
      failureAccessibilityLabel: "Dismiss error"
    ) {
      model.list.dismissFailure()
    }
  }

  private static func message(for error: any Error) -> String {
    if let error = error as? HarmonyError { return "\(error)" }
    return error.localizedDescription
  }
}
