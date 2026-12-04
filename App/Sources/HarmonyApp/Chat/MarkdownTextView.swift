import AlightUIOutsiderUI
import MarkdownUI
import SwiftUI

/// Markdown rendered in the app's theme.
struct MarkdownTextView: View {
  var text: String

  var body: some View {
    Markdown(text)
      .markdownTheme(.native)
  }
}

extension Theme {
  @MainActor fileprivate static var native: Theme {
    Theme()
      .text {
        ForegroundColor(.primary)
        BackgroundColor(.clear)
        FontSize(ChatTypography.bodySize)
      }
      .paragraph {
        $0.label
          .lineSpacing(ChatTypography.lineSpacing)
          .markdownMargin(top: 0, bottom: ChatTypography.paragraphSpacing)
      }
      .listItem { $0.label.markdownMargin(top: ChatTypography.listItemSpacing) }
      .code {
        ForegroundColor(.primary)
        BackgroundColor(Color.alightRaised)
        FontFamilyVariant(.monospaced)
        FontSize(ChatTypography.bodySize - 1)
      }
      .codeBlock { configuration in
        configuration.label
          .font(.body.monospaced())
          .padding(10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .alightSurface(.tinted(Color.secondary.opacity(0.08)), in: RoundedRectangle(cornerRadius: 8))
      }
      .heading1 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[0], weight: .bold))
      }
      .heading2 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[1], weight: .bold))
      }
      .heading3 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[2], weight: .bold))
      }
      .heading4 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[3], weight: .bold))
      }
      .heading5 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[4], weight: .semibold))
      }
      .heading6 { configuration in
        configuration.label
          .font(.system(size: ChatTypography.headingSizes[5], weight: .semibold))
      }
      .table { configuration in
        // Lines between rows only, and a table wider than the message scrolls
        // sideways instead of squeezing its columns.
        ScrollView(.horizontal) {
          configuration.label
            .fixedSize(horizontal: true, vertical: true)
            .markdownTableBorderStyle(
              TableBorderStyle(.insideHorizontalBorders, color: Color.secondary.opacity(0.25))
            )
            .markdownTableBackgroundStyle(.clear)
        }
        .scrollIndicators(.hidden)
        .markdownMargin(top: 4, bottom: 16)
      }
      .tableCell { configuration in
        configuration.label
          .markdownTextStyle {
            if configuration.row == 0 {
              FontWeight(.semibold)
            }
          }
          .fixedSize(horizontal: true, vertical: true)
          .padding(.vertical, 10)
          .padding(.trailing, 24)
      }
      .blockquote { configuration in
        HStack(spacing: 8) {
          RoundedRectangle(cornerRadius: 2)
            .fill(Color.secondary.opacity(0.25))
            .frame(width: 3)
          configuration.label
            .italic()
        }
      }
  }
}
