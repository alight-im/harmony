import SwiftUI

/// A text field whose buffer lives here; the app hears each edit, and its text replaces the buffer only when it differs.
struct WasmTextField: View {
  let text: String
  let prompt: String
  let isSecure: Bool
  let write: (String) -> Void
  @State private var buffer = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    Group {
      if isSecure { SecureField(prompt, text: $buffer) } else { TextField(prompt, text: $buffer) }
    }
    .focused($isFocused)
    .onAppear { buffer = text }
    .onChange(of: text) { _, new in if !isFocused || new != buffer { buffer = new } }
    .onChange(of: buffer) { _, new in if new != text { write(new) } }
  }
}
