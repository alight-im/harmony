import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// The Chat Bot's reply as texts: each paragraph its own bubble. A new reply
/// shows them one at a time, with the typing dots in between, and a reply
/// still being written shows only its finished paragraphs.
struct BotTextBubbles: View {
  let text: String
  /// Whether the reply is still being written.
  let streaming: Bool
  /// Whether the reply just arrived, so its texts come in one by one.
  let fresh: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealed: Int?

  /// The texts the reply makes: its paragraphs, without empty ones.
  static func texts(in text: String) -> [String] {
    text.replacingOccurrences(of: "\r\n", with: "\n")
      .components(separatedBy: "\n\n")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  var body: some View {
    let all = Self.texts(in: text)
    // While writing, the last paragraph may be half done: it waits.
    let finished = streaming ? Array(all.dropLast()) : all
    let shown = min(revealed ?? (fresh && !reduceMotion ? min(1, finished.count) : finished.count), finished.count)
    VStack(alignment: .leading, spacing: 6) {
      ForEach(Array(finished.prefix(shown).enumerated()), id: \.offset) { _, paragraph in
        BotTextBubble(text: paragraph)
          .transition(.opacity.combined(with: .move(edge: .bottom)))
      }
      if streaming || shown < finished.count {
        TypingIndicator().transition(.opacity)
      }
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: shown)
    .task(id: finished.count) {
      guard fresh, !reduceMotion else { revealed = finished.count; return }
      var count = revealed ?? min(1, finished.count)
      while count < finished.count {
        // Longer texts take a little longer to "type".
        let length = finished[count].count
        let delay = min(1_600, max(650, length * 18))
        guard await Task.sleepUnlessCancelled(for: .milliseconds(delay)) else { return }
        count += 1
        revealed = count
      }
      revealed = count
    }
  }
}
