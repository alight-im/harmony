import HarmonyClient
import SwiftUI

/// A small pill at the top of the main surface that says when the app is
/// offline, reconnecting or catching up with the server, and shows the last
/// failure of the conversation list with a way to dismiss it.
struct ConnectionBanner: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    VStack(spacing: 6) {
      if let status {
        HStack(spacing: 6) {
          if status.isBusy {
            ProgressView().controlSize(.mini)
          } else {
            Image(systemName: "wifi.slash").font(.caption)
          }
          Text(status.text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .transition(.move(edge: .top).combined(with: .opacity))
      }
      if let failure = model.list.failure {
        Button {
          model.list.dismissFailure()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle").font(.caption)
            Text(Self.message(for: failure)).lineLimit(2)
            Image(systemName: "xmark").font(.caption2.weight(.bold))
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(.red)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss error")
      }
    }
    .padding(.top, Platform.isPhone ? 8 : 12)
    .animation(.snappy(duration: 0.25), value: status)
  }

  /// What to show for the connection, or `nil` when everything is current.
  private var status: ConnectionStatus? {
    ConnectionStatus.make(for: model.connectionState, isSynced: model.list.isSynced)
  }

  private static func message(for error: any Error) -> String {
    if let error = error as? HarmonyError { return "\(error)" }
    return error.localizedDescription
  }
}
