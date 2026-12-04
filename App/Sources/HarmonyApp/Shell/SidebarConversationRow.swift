import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// A pinned conversation shows its kind before the title. In Recents, work
/// conversations carry a code icon after the title. The row also shows
/// whether a reply is generating or unread.
struct SidebarConversationRow: View {
  var conversation: ConversationRecord
  var isSelected: Bool
  /// Whether the row leads with its kind's icon, as pinned ones do.
  var showsKindIcon = false
  var onSelect: () -> Void
  /// The menu's prompts are presented by the shell, over the whole window,
  /// not from inside the sidebar (``ShellPresentation``).
  @Environment(\.presentFromShell) private var presentFromShell
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    HStack(spacing: 12) {
      HStack(spacing: 12) {
        if conversation.temporary != nil {
          Image(systemName: "eye.slash")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(width: 22)
        } else if showsKindIcon {
          Image(systemName: conversation.kind == .work ? "cube" : "bubble.left")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(width: 22)
        }
        if !showsKindIcon, conversation.kind == .work {
          Image(systemName: "chevron.left.forwardslash.chevron.right")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Work")
        }
        Text(conversation.title)
          .lineLimit(1)
      }
      // Cross-device run indicator: a spinner while a reply is generating,
      // else an unread dot.
      if conversation.runState != .idle {
        ProgressView()
          .controlSize(.mini)
          .tint(Color.alightLabel)
      } else if conversation.unread {
        Circle()
          .fill(Color.primary)
          .frame(width: 7, height: 7)
      }
    }
    .font(.body)
    .foregroundStyle(.primary)
    .padding(.vertical, 7)
    .padding(.horizontal, 10)
    .frame(minHeight: AlightMetrics.minimumTapTarget)
    .alightSurface(
      .tinted(
        isSelected
          ? (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
          : .clear
      ),
      in: RoundedRectangle(cornerRadius: 14, style: .continuous)
    )
    .animation(.snappy(duration: 0.18), value: isSelected)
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
