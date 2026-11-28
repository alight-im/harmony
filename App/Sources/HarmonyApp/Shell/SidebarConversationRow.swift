import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// One conversation in the sidebar: a pin for a pinned one, a hammer for a
/// work one while the list mixes kinds (``marksWork``; the Work tab's sidebar
/// lists work ones only, so they need no mark), the title, and a spinner
/// while a reply is generating or a dot for an unread one. Its context menu
/// holds every action on it (``ConversationMenuItems``).
struct SidebarConversationRow: View {
  var conversation: ConversationRecord
  var isSelected: Bool
  /// Whether a work conversation gets a hammer, for a mixed list.
  var marksWork = false
  var onSelect: () -> Void
  @State private var prompt: ConversationPrompt?

  var body: some View {
    HStack(spacing: 12) {
      HStack(spacing: 6) {
        if marksWork, conversation.kind == .work {
          Image(systemName: "hammer")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        if conversation.temporary != nil {
          Image(systemName: "eye.slash")
            .font(.caption2)
            .foregroundStyle(.secondary)
        } else if conversation.pinned != nil {
          Image(systemName: "pin.fill")
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        Text(conversation.title)
          .lineLimit(1)
      }
      Spacer()
      // Cross-device run indicator: a spinner while a reply is generating,
      // else an unread dot.
      if conversation.runState != .idle {
        ProgressView()
          .controlSize(.mini)
          .tint(Color.harmonySurfaceForeground)
      } else if conversation.unread {
        Circle()
          .fill(Color.harmonySurfaceForeground)
          .frame(width: 7, height: 7)
      }
    }
    .font(.body)
    .foregroundStyle(.primary)
    .padding(.vertical, 4)
    .padding(.horizontal, 8)
    .frame(minHeight: Constants.minimumTapTarget)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(isSelected ? Color.harmonySurface : Color.clear)
    )
    .sidebarTap(onSelect)
    .contextMenu {
      ConversationMenuItems(conversation: conversation, prompt: $prompt)
    }
    .conversationPrompts(for: conversation, prompt: $prompt)
    .accessibilityLabel(conversation.title)
  }
}
