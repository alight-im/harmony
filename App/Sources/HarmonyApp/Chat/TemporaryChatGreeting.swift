import HarmonyCore
import SwiftUI

/// The new-chat screen while temporary chats are on: what that means, and
/// whether replies read memory.
struct TemporaryChatGreeting: View {
  @Environment(AppModel.self) private var app
  @State private var choosing = false

  var body: some View {
    VStack(spacing: 6) {
      Text("Temporary chat")
        .font(.system(size: 17, weight: .semibold))
      Text("This chat won't appear in history, and memory learns nothing from it.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      Button { choosing = true } label: {
        HStack(spacing: 6) {
          Text(app.newTemporary == .unpersonalized ? "Unpersonalized" : "Personalized")
          Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity)
    .padding(.horizontal, 24)
    .sheet(isPresented: $choosing) {
      TemporaryChatSettingsSheet()
    }
  }
}
