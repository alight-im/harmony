import HarmonyClient
import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// A page attached to a message or the composer, shown as a link to it
/// rather than its XML (PAPER.md, Pages in chats): like an artifact card,
/// the page's icon and title over the top of the page itself, cut off and
/// fading out. A tap opens the page.
struct PaperPageCard: View {
  let page: String
  /// The title the attachment carries, for a page not loaded or deleted.
  let fallbackTitle: String
  var width: CGFloat = 240
  var height: CGFloat = 150
  /// Whether a tap opens the page (not in the composer, where it waits).
  var opens = true
  @Environment(AppModel.self) private var app
  @Environment(\.openPaperPage) private var openPaperPage

  var body: some View {
    let record = app.paper.page(page)
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        PaperPageIcon(icon: record?.icon, size: 15)
        Text(record?.title ?? fallbackTitle)
          .font(.subheadline.weight(.semibold))
          .lineLimit(1)
      }
      preview(of: record)
    }
    .padding(12)
    .frame(width: width, height: height, alignment: .topLeading)
    .background(Color.harmonySurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .onTapGesture { if opens { open() } }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Page \(record?.title ?? fallbackTitle)")
    .accessibilityAddTraits(opens ? .isButton : [])
  }

  /// The page's first blocks as it reads, fading out where the card cuts it.
  @ViewBuilder
  private func preview(of record: PageRecord?) -> some View {
    let lines = record.map { PaperOutline.lines(of: $0.blocks) }?.prefix(8) ?? []
    VStack(alignment: .leading, spacing: 3) {
      ForEach(Array(lines), id: \.id) { line in
        Text(previewText(line))
          .font(.system(size: line.kind.paperIsBold ? 12 : 11, weight: line.kind.paperIsBold ? .semibold : .regular))
          .foregroundStyle(line.kind.paperIsBold ? .primary : .secondary)
          .lineLimit(2)
          .padding(.leading, CGFloat(line.depth) * 8)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .clipped()
    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
  }

  private func previewText(_ line: PaperLine) -> String {
    let text = line.kind == .page
      ? app.paper.page(line.text)?.title ?? "Page" : PaperInlineMarkdown.plainText(line.text)
    switch line.kind {
    case .bulleted: return "• " + text
    case .todo: return (line.checked == true ? "☑ " : "☐ ") + text
    case .divider: return "—"
    default: return text
    }
  }

  private func open() {
    if let openPaperPage { openPaperPage(page) } else { app.openPaperPage(page) }
  }
}
