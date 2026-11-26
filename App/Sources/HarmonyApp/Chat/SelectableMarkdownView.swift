import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Markdown whose text can be selected like any iOS text: press and hold a
/// word, then drag the handles, across paragraphs and list items. Code blocks
/// and tables keep their own views between the runs of text.
struct SelectableMarkdownView: View {
  var text: String

  var body: some View {
    #if os(iOS)
      VStack(alignment: .leading, spacing: 10) {
        ForEach(Array(MarkdownChunk.split(text).enumerated()), id: \.offset) { _, chunk in
          switch chunk {
          case .prose(let prose):
            SelectableText(text: MarkdownAttributedText.build(prose))
          case .block(let block):
            MarkdownTextView(text: block)
          }
        }
      }
    #else
      MarkdownTextView(text: text)
        .textSelection(.enabled)
    #endif
  }
}
