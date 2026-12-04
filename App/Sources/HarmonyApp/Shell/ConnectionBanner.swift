import HarmonyClient
import AlightUIOutsiderUI
import SwiftUI

/// A small pill at the top of the main surface that says when the app is
/// offline, reconnecting or catching up with the server, and shows the last
/// failure of the conversation list with a way to dismiss it.
struct ConnectionBanner: View {
  static let statusKey = "developer.syncAndConnectionBanners"
  @AppStorage(ConnectionBanner.statusKey) private var showStatus = false
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 6) {
      // The connection's state and the list's failure, as banners: the
      // state stays while it lasts, the failure until it is dismissed.
      if let status {
        AlightBannerCard(
          text: status.text, systemImage: status.isBusy ? nil : "wifi.slash", showsProgress: status.isBusy,
          tint: .secondary
        )
        .transition(.move(edge: .top).combined(with: .opacity))
      }
      if let failure = model.list.failure {
        AlightBannerCard(
          text: Self.message(for: failure), systemImage: "exclamationmark.triangle", tint: .red,
          onClose: { model.list.dismissFailure() }
        )
        .transition(.move(edge: .top).combined(with: .opacity))
      }
    }
    .alightBannerPlacement()
    .animation(.snappy(duration: 0.25), value: status)
  }

  /// What to show for the connection, or `nil` when everything is current.
  private var status: ConnectionStatus? {
    guard showStatus else { return nil }
    return ConnectionStatus.make(for: model.connectionState, isSynced: model.list.isSynced)
  }

  private static func message(for error: any Error) -> String {
    if let error = error as? HarmonyError { return "\(error)" }
    return error.localizedDescription
  }
}
