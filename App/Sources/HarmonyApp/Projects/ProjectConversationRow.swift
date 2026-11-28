import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// One conversation on a project's page: its title with a pin, spinner or
/// unread dot, when it last changed, and the actions of its context menu
/// (rename, pin, move to another project, archive, delete).
struct ProjectConversationRow: View {
  var conversation: ConversationRecord
  @State private var prompt: ConversationPrompt?

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          if conversation.pinned != nil {
            Image(systemName: "pin.fill")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
          Text(conversation.title)
            .font(.body)
            .lineLimit(2)
          // Server-authoritative, cross-device: spinner while a reply is
          // generating, else an unread dot for a completed reply not yet seen.
          if conversation.runState != .idle {
            ProgressView()
              .controlSize(.mini)
              .tint(Color.harmonySurfaceForeground)
              .accessibilityLabel("Generating")
          } else if conversation.unread {
            Circle()
              .fill(Color.harmonySurfaceForeground)
              .frame(width: 7, height: 7)
              .accessibilityLabel("Unread reply")
          }
        }
        Text("Updated \(DateFormattingService().relative(Date(milliseconds: conversation.updated)))")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
    }
    .padding(.vertical, 2)
    .contentShape(Rectangle())
    .contextMenu {
      ConversationMenuItems(conversation: conversation, prompt: $prompt)
    }
    .conversationPrompts(for: conversation, prompt: $prompt)
  }
}
