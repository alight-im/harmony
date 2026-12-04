import Foundation
import Logging

/// Markdown read for its inline styling only: bold, italic, code and links
/// show, while line breaks stay as written and nothing turns into a heading
/// or a block, so the text keeps the size of the view it sits in.
enum InlineMarkdown {
  /// `text` as styled inline Markdown, or as plain text when it does not
  /// parse.
  static func attributed(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(
      interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
    do {
      return try AttributedString(markdown: text, options: options)
    } catch {
      // Text that is not valid Markdown is shown as written: the documented
      // result, not a failure to report on every redraw. Only the code is
      // logged: the parser's text can quote the person's words.
      Logger(label: "harmony.inline-markdown")
        .debug("text shown as written", metadata: ["code": "\((error as NSError).code)"])
      return AttributedString(text)
    }
  }
}
