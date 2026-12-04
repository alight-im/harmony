import HarmonyClient
import HarmonyCore
import AlightUI
import SwiftUI

/// One conversation in the sidebar: in Pinned, its kind's icon before the
/// title (a bubble for a chat, a hammer for Work); in Recents the title
/// alone, with a small code mark after it on a work one while the list mixes
/// kinds (``marksWork``; the Work tab's sidebar lists work ones only, so
/// they need no mark). A spinner shows while a reply is generating, else a
/// dot for an unread one. Its context menu holds every action on it
/// (``ConversationMenuItems``).
struct SidebarConversationRow: View {
  var conversation: ConversationRecord
  var isSelected: Bool
  /// Whether a work conversation gets its mark, for a mixed list.
  var marksWork = false
  /// Whether the row leads with its kind's icon, as pinned ones do.
  var showsKindIcon = false
  var onSelect: () -> Void
  /// The menu's prompts are presented by the shell, over the whole window,
  /// not from inside the sidebar (``ShellPresentation``).
  @Environment(\.presentFromShell) private var presentFromShell

  var body: some View {
    HStack(spacing: 12) {
      HStack(spacing: 12) {
        if conversation.temporary != nil {
          Image(systemName: "eye.slash")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(width: 22)
        } else if showsKindIcon {
          Image(systemName: conversation.kind == .work ? "hammer" : "bubble.left")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(width: 22)
        }
        Text(conversation.title)
          .lineLimit(1)
      }
      Spacer()
      if marksWork, !showsKindIcon, conversation.kind == .work {
        Image(systemName: "chevron.left.forwardslash.chevron.right")
          .font(.caption2)
          .foregroundStyle(.tertiary)
          .accessibilityLabel("Work")
      }
      // Cross-device run indicator: a spinner while a reply is generating,
      // else an unread dot.
      if conversation.runState != .idle {
        ProgressView()
          .controlSize(.mini)
          .tint(Color.alightLabel)
      } else if conversation.unread {
        Circle()
          .fill(Color.alightLabel)
          .frame(width: 7, height: 7)
      }
    }
    .font(.body)
    .foregroundStyle(.primary)
    .padding(.vertical, 4)
    .padding(.horizontal, 8)
    .frame(minHeight: Constants.minimumTapTarget)
    .alightSurface(isSelected ? .raised : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .sidebarTap(onSelect)
    .contextMenu {
      ConversationMenuItems(conversation: conversation, prompt: shellPrompt)
    }
    .accessibilityLabel(conversation.title)
  }

  /// Hands the prompt the menu asks for to the shell.
  private var shellPrompt: Binding<ConversationPrompt?> {
    Binding(
      get: { nil },
      set: { prompt in
        if let prompt { presentFromShell(.conversation(conversation, prompt)) }
      })
  }
}
