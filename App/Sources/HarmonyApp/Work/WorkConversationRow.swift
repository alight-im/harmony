import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// One conversation in the Work list: its title with a pin, spinner,
/// warning or unread dot, and below it the machine and folder it works in,
/// its type and when it last changed. Compact rows keep only the title line.
struct WorkConversationRow: View {
  var conversation: ConversationRecord
  /// The name of the computer it works on, or "Cloud".
  var machine: String
  var isCompact = false
  @State private var prompt: ConversationPrompt?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        if conversation.pinned != nil {
          Image(systemName: "pin.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Text(conversation.title)
          .font(.body.weight(.medium))
          .lineLimit(isCompact ? 1 : 2)
        Spacer(minLength: 8)
        status
      }
      if !isCompact {
        Text(details)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .padding(.vertical, isCompact ? 2 : 6)
    .contentShape(Rectangle())
    .contextMenu {
      ConversationMenuItems(conversation: conversation, prompt: $prompt)
    }
    .conversationPrompts(for: conversation, prompt: $prompt)
  }

  /// Server-authoritative, cross-device: a spinner while a reply runs, a
  /// warning when the last one failed, else a dot for an unseen reply.
  @ViewBuilder private var status: some View {
    if conversation.runState != .idle {
      ProgressView()
        .controlSize(.small)
        .tint(Color.harmonySurfaceForeground)
        .accessibilityLabel("Running")
    } else if conversation.failure != nil {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
        .accessibilityLabel("Needs attention")
    } else if conversation.unread {
      Circle()
        .fill(Color.harmonySurfaceForeground)
        .frame(width: 8, height: 8)
        .accessibilityLabel("Unread reply")
    }
  }

  /// "Mac mini · harmony · Review · 5 min ago".
  private var details: String {
    var parts = [machine]
    if let folder = conversation.folder { parts.append((folder as NSString).lastPathComponent) }
    switch WorkConversationType(conversation) {
    case .review: parts.append("Review")
    case .switchedFromChat: parts.append("From Chat")
    case .work: break
    }
    if conversation.archived != nil { parts.append("Archived") }
    parts.append(DateFormattingService().relative(Date(milliseconds: conversation.updated)))
    return parts.joined(separator: " · ")
  }
}
