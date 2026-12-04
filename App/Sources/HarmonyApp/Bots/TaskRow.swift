import Foundation
import HarmonyCore
import SwiftUI

/// Shows the last result, schedule and activity of a real Agent Bot.
struct TaskRow: View {
  let task: BotTask

  private var icon: String {
    if let first = task.bot.name.first, first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
      return String(first)
    }
    let text = task.bot.name.lowercased()
    if text.contains("mail") || text.contains("reply") { return "📬" }
    if text.contains("search") || text.contains("check") { return "🔎" }
    if text.contains("account") || text.contains("password") { return "🔑" }
    if task.nextRun != nil { return "⏰" }
    return "📋"
  }

  var body: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
          Text(task.bot.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
          if !task.bot.enabled {
            Image(systemName: "pause.circle.fill").accessibilityLabel("Paused")
          } else if task.nextRun != nil {
            Image(systemName: "clock.fill").accessibilityLabel("Scheduled")
          }
          if let thread = task.conversation, thread.runState != .idle {
            ProgressView().controlSize(.small).accessibilityLabel("Running")
          }
        }
        .font(.caption).foregroundStyle(.secondary)
        Text(task.conversation?.failure ?? task.preview)
          .foregroundStyle(.secondary).lineLimit(2)
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      Text(icon).font(.title2).frame(width: 44, height: 44)
        .background(.primary.opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityHidden(true)
    }
    .padding(.vertical, 22)
    .contentShape(Rectangle())
  }
}
