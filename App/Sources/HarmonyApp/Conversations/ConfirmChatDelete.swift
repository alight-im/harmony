import AlightUIOutsiderUI
import SwiftUI

/// Asks before a chat is deleted, in a small popover pointing at the chat.
struct ConfirmChatDelete: ViewModifier {
  @Binding var isPresented: Bool
  let title: String
  let onDelete: () -> Void

  func body(content: Content) -> some View {
    content.popover(isPresented: $isPresented) {
      VStack(spacing: 18) {
        VStack(spacing: 6) {
          Text("Delete chat?")
            .font(.headline)
          Text(title)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
        .multilineTextAlignment(.center)
        Button(role: .destructive) {
          isPresented = false
          onDelete()
        } label: {
          Text("Delete")
            .font(.body.weight(.semibold))
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, minHeight: 44)
            .alightSurface(.tinted(Color.red.opacity(0.14)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
      }
      .padding(.horizontal, 22)
      .padding(.top, 24)
      .padding(.bottom, 20)
      .frame(width: 250)
      .presentationCompactAdaptation(.popover)
    }
  }
}
