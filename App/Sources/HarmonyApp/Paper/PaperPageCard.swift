import HarmonyClient
import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// A page attached to a message or the composer, shown as a link to it
/// rather than its XML (PAPER.md, Pages in chats), as Claude shows a
/// document: the page itself, tilted, about 70 % of the card's width, a
/// little below its top and running off its bottom. A tap opens the page.
struct PaperPageCard: View {
  let page: String
  /// The title the attachment carries, for a page not loaded or deleted.
  let fallbackTitle: String
  var width: CGFloat = 150
  var height: CGFloat = 112.5
  /// Whether a tap opens the page (not in the composer, where it waits).
  var opens = true
  @Environment(AppModel.self) private var app
  @Environment(\.openPaperPage) private var openPaperPage

  /// The page's scale against a 150-point card, which its text is set for.
  private var scale: CGFloat { width / 150 }

  var body: some View {
    let record = app.paper.page(page)
    let shape = RoundedRectangle(cornerRadius: 16 * min(1, scale), style: .continuous)
    ZStack(alignment: .top) {
      Color.alightRaised
      sheet(of: record)
        .frame(width: width * 0.7, height: height * 1.1, alignment: .top)
        .rotationEffect(.degrees(-4), anchor: .top)
        .offset(y: height * 0.14)
    }
    .frame(width: width, height: height)
    .clipShape(shape)
    .contentShape(shape)
    .onTapGesture { if opens { open() } }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Page \(record?.title ?? fallbackTitle)")
    .accessibilityAddTraits(opens ? .isButton : [])
  }

  /// The page: its icon and title over its first blocks, on paper.
  private func sheet(of record: PageRecord?) -> some View {
    VStack(alignment: .leading, spacing: 5 * scale) {
      HStack(spacing: 4 * scale) {
        PaperPageIcon(icon: record?.icon, size: 10 * scale)
        Text(record?.title ?? fallbackTitle)
          .font(.system(size: 10 * scale, weight: .bold))
          .lineLimit(2)
      }
      preview(of: record)
    }
    .padding(10 * scale)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .alightSurface(.page, in: RoundedRectangle(cornerRadius: 6 * scale, style: .continuous))
    .shadow(color: .black.opacity(0.12), radius: 12 * scale, y: 2 * scale)
  }

  /// The page's first blocks as it reads.
  @ViewBuilder
  private func preview(of record: PageRecord?) -> some View {
    let lines = record.map { PaperOutline.lines(of: $0.blocks) }?.prefix(12) ?? []
    VStack(alignment: .leading, spacing: 2 * scale) {
      ForEach(Array(lines), id: \.id) { line in
        Text(previewText(line))
          .font(.system(size: (line.kind.paperIsBold ? 7.5 : 7) * scale, weight: line.kind.paperIsBold ? .semibold : .regular))
          .foregroundStyle(line.kind.paperIsBold ? .primary : .secondary)
          .lineLimit(3)
          .padding(.leading, CGFloat(line.depth) * 5 * scale)
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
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
