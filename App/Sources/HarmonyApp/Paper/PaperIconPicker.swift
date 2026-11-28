import Foundation
import HarmonyCore
import SwiftUI

/// Picks a page's icon (PAPER.md, A page: Change icon): an emoji from the
/// grid or typed, or none.
struct PaperIconPicker: View {
  let current: String?
  let onPick: (String?) -> Void
  @State private var typed = ""
  @Environment(\.dismiss) private var dismiss

  private static let emojis = Array(
    "📄📝📚📖🗒️📌📎🗂️📁📊📈🗓️⏰✅☑️⭐️🌟✨🔥💡🎯🚀🛠️⚙️🔧🧪🔬💻🖥️📱⌨️🎨🖌️🎵🎬📷🏠🏢🌍✈️🚗🍎☕️🍕🎉🎁❤️💙💚💛💜🖤🤍🧠👋🙌👀🤝💬📣🔒🔑🧭🗺️🏁🏆🎓📦🧾💰📮🌱🌳🌸☀️🌙⚡️❄️🌊🐾🐶🐱🦊🐝"
  ).map(String.init)

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack {
            TextField("Type or paste an emoji", text: $typed)
              .textFieldStyle(.roundedBorder)
              .onSubmit(useTyped)
            Button("Use", action: useTyped)
              .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
          }
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Self.emojis, id: \.self) { emoji in
              Button {
                pick(emoji)
              } label: {
                Text(emoji)
                  .font(.system(size: 28))
                  .frame(width: 44, height: 44)
                  .background(
                    emoji == current ? Color.accentColor.opacity(0.18) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
              }
              .buttonStyle(.plain)
            }
          }
        }
        .padding()
      }
      .navigationTitle("Icon")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        if current != nil {
          ToolbarItem(placement: .destructiveAction) { Button("Remove", role: .destructive) { pick(nil) } }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func useTyped() {
    let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return }
    pick(String(first))
  }

  private func pick(_ icon: String?) {
    onPick(icon)
    dismiss()
  }
}
