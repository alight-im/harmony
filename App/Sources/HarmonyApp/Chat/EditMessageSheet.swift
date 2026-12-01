import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// Full-screen editor for a sent user message, shaped like the main composer.
/// Saving sends the text as a new version of the message.
///
/// Changing a message's attachments is not offered: `ConversationModel.edit`
/// keeps the original ones, which show here without a remove button.
struct EditMessageSheet: View {
  let model: ConversationModel
  let original: ChatMessage
  let onSave: (String) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var text: String
  @FocusState private var focused: Bool

  init(model: ConversationModel, original: ChatMessage, onSave: @escaping (String) -> Void) {
    self.model = model
    self.original = original
    self.onSave = onSave
    _text = State(initialValue: original.text)
  }

  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var canSave: Bool { !trimmed.isEmpty }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        card
          .padding(.horizontal, 12)
          .padding(.bottom, 8)
      }
      .navigationTitle("Edit message")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "xmark")
          }
        }
      }
    }
    .onAppear { focused = true }
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !original.attachments.isEmpty {
        AttachmentCarouselView(attachments: original.attachments, side: 72, alignment: .leading)
      }
      TextField("Message", text: $text, axis: .vertical)
        .lineLimit(1...10)
        .focused($focused)
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
      HStack(spacing: 8) {
        // New attachments need an upload path HarmonyClient does not have yet.
        Image(systemName: "plus")
          .font(.title3)
          .frame(width: 44, height: 44)
          .foregroundStyle(.secondary.opacity(0.5))
        ModelPickerChip(model: model)
        Spacer()
        // Voice input needs a transcription service HarmonyClient does not have yet.
        Image(systemName: "mic")
          .font(.title3)
          .frame(width: 44, height: 44)
          .foregroundStyle(.secondary.opacity(0.5))
        Button(action: save) {
          Image(systemName: "arrow.up")
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.harmonySurface)
            .frame(width: 38, height: 38)
            .background(
              canSave ? Color.harmonySurfaceForeground : Color.secondary.opacity(0.3), in: Circle())
        }
        .disabled(!canSave)
        .accessibilityLabel("Save")
      }
      .buttonStyle(.plain)
      .foregroundStyle(.primary)
    }
    .padding(10)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
  }

  private func save() {
    guard canSave else { return }
    onSave(trimmed)
    dismiss()
  }
}
