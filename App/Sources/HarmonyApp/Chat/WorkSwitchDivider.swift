import HarmonyCore
import SwiftUI

/// Where a chat switched to Work, shown in its transcript under the message
/// the switch follows (docs/DATA.md, Chats that switch to Work).
struct WorkSwitchDivider: View {
  /// The switch, from the conversation's `upgrade`.
  var upgrade: WorkUpgrade
  /// Where it works now: the folder's name and computer, such as
  /// "harmony on Mac mini", or "Cloud".
  var place: String

  var body: some View {
    VStack(spacing: 4) {
      HStack(spacing: 10) {
        line
        Label("Switched to Work", systemImage: "hammer")
          .font(.footnote.weight(.semibold))
          .layoutPriority(1)
        line
      }
      Text(detail)
        .font(.caption)
        .multilineTextAlignment(.center)
    }
    .foregroundStyle(.secondary)
    .padding(.vertical, 6)
    .accessibilityElement(children: .combine)
  }

  /// The place, and why the model switched when it did.
  private var detail: String {
    guard let reason = upgrade.reason, !reason.isEmpty else { return place }
    return "\(place) · \(reason)"
  }

  private var line: some View {
    Rectangle()
      .fill(.quaternary)
      .frame(height: 1)
  }
}
