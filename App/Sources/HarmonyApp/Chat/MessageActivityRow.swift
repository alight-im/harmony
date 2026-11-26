import HarmonyCore
import SwiftUI

/// The tappable line above a reply ("Thinking", "Thought, used 2 tools") that
/// opens the activity sheet.
struct MessageActivityRow: View {
  var activity: MessageActivity
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if activity.hasFailure {
          ToolCallIcon(status: .failed)
            .frame(width: 18, height: 18)
            .foregroundStyle(.secondary)
            .padding(.trailing, 2)
        }
        if activity.working {
          GlowingText(text: activity.title)
        } else {
          Text(activity.title)
            .foregroundStyle(.secondary)
        }
        if activity.hasDetails {
          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
        }
        Spacer(minLength: 0)
      }
      .font(.subheadline.weight(.medium))
      .lineLimit(1)
      .padding(.vertical, 9)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!activity.hasDetails)
    .accessibilityLabel(activity.title)
  }
}
