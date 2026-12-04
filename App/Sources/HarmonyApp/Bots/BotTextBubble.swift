import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI
import Logging

/// One text from the Bot: a soft grey bubble with inline formatting.
struct BotTextBubble: View {
  let text: String

  var body: some View {
    Text(Self.formatted(text))
      .font(.body)
      .textSelection(.enabled)
      .padding(.horizontal, 16)
      .padding(.vertical, 11)
      .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.trailing, 44)
  }

  /// Bold, italics and links; text that is not valid Markdown is shown as
  /// written.
  static func formatted(_ text: String) -> AttributedString {
    do {
      return try AttributedString(
        markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    } catch {
      // Not Markdown the parser takes: the Bot's words stand as written.
      Logger(label: "harmony.bot-text")
        .debug("text shown as written", metadata: ["code": "\((error as NSError).code)"])
      return AttributedString(text)
    }
  }
}
