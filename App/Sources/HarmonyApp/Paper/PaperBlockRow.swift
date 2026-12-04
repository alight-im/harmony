import HarmonyClient
import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// One block of a page (PAPER.md, Blocks): its handle (the Mac's pointer
/// only), its marker (bullet, number, checkbox, disclosure, quote bar) and
/// its content, indented by depth. Text is edited in place; the handle drags
/// the block and opens its menu; on touch a block is dragged in selection
/// mode; a block dropped on it lands just under it.
struct PaperBlockRow: View {
  let line: PaperLine
  /// The number a numbered block shows.
  let number: Int?
  /// Whether an open toggle has nothing inside.
  let isEmptyToggle: Bool
  let document: PaperDocument
  let onOpenPage: (String) -> Void
  let onMenu: (PaperBlockMenuRequest) -> Void
  @State private var isHovered = false
  @State private var isTargeted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .top, spacing: 4) {
        if document.isSelecting { selectionCircle }
        #if os(macOS)
          handle
        #endif
        marker
        content
      }
      if isEmptyToggle {
        Text("Empty toggle")
          .font(.subheadline)
          .foregroundStyle(.tertiary)
          .padding(.leading, 56)
      }
    }
    .padding(.leading, CGFloat(line.depth) * 24)
    .padding(.top, topSpacing)
    .padding(.vertical, Self.verticalPadding)
    .frame(minHeight: document.isSelecting ? 44 : nil, alignment: .leading)
    .padding(.horizontal, document.isSelecting ? 6 : 0)
    .alightSurface(
      .tinted(isSelected ? Color.primary.opacity(0.12) : Color.clear),
      in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    .overlay(alignment: .bottomLeading) {
      if isTargeted {
        Capsule()
          .fill(Color.primary)
          .frame(height: 3)
          .padding(.leading, CGFloat(line.depth + (line.kind.holdsChildren ? 1 : 0)) * 24 + 26)
      }
    }
    .onHover { isHovered = $0 }
    .dropDestination(for: String.self) { items, _ in
      guard let id = items.compactMap(PaperDragItem.blockID(in:)).first else { return false }
      document.move(id, below: line.id)
      return true
    } isTargeted: { isTargeted = $0 }
    .overlay {
      // While selecting, a tap anywhere on the block selects it.
      if document.isSelecting {
        Color.clear.contentShape(Rectangle()).onTapGesture(perform: toggleSelected)
      }
    }
    .modifier(PaperTouchBlockDrag(line: line, isEnabled: document.isSelecting))
  }

  private var isSelected: Bool { document.selection.contains(line.id) }

  /// The space above and below each block: roomy enough to tap one block
  /// and not its neighbour, like Notes and Notion.
  private static let verticalPadding: CGFloat = 5

  private var topSpacing: CGFloat {
    switch line.kind {
    case .heading1: 18
    case .heading2: 14
    case .heading3, .heading4: 10
    default: 0
    }
  }

  /// The height of the block's first line, so markers sit on it.
  private var firstLineHeight: CGFloat {
    let font = PaperAttributedText.baseFont(PaperTextAppearance(line: line))
    #if canImport(UIKit)
      return font.lineHeight
    #else
      return ceil(font.ascender - font.descender + font.leading)
    #endif
  }

  // MARK: Pieces

  private var selectionCircle: some View {
    Button(action: toggleSelected) {
      Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
        .font(.title3)
        .foregroundStyle(isSelected ? Color.primary : .secondary)
        .frame(width: 30, height: max(firstLineHeight, 30))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(isSelected ? "Deselect block" : "Select block")
  }

  /// The ☰ handle, on the Mac only: shown while the pointer is over the
  /// block or the page selects blocks. Touch has the keyboard toolbar and
  /// the context menus instead.
  private var handle: some View {
    let shows = isHovered || document.isSelecting
    return Image(systemName: "line.3.horizontal")
      .font(.caption.weight(.bold))
      .foregroundStyle(.tertiary)
      .frame(width: 18, height: firstLineHeight)
      .contentShape(Rectangle())
      .opacity(shows ? 1 : 0)
      .onTapGesture { onMenu(PaperBlockMenuRequest(lineID: line.id, mode: .block)) }
      .draggable(PaperDragItem.block(line.id)) {
        Label(PaperInlineMarkdown.plainText(line.text).prefix(40), systemImage: line.kind.paperSymbol)
          .padding(8)
      }
      .accessibilityLabel("Block options")
      .accessibilityAddTraits(.isButton)
  }

  @ViewBuilder
  private var marker: some View {
    switch line.kind {
    case .bulleted:
      Text(["•", "◦", "▪"][line.depth % 3])
        .font(.body.bold())
        .frame(width: 22, height: firstLineHeight)
        .contextMenu { blockMenu }
    case .numbered:
      Text(numberLabel)
        .monospacedDigit()
        .frame(minWidth: 22, alignment: .trailing)
        .frame(height: firstLineHeight)
        .contextMenu { blockMenu }
    case .todo:
      Button {
        document.toggleChecked(line.id)
      } label: {
        Image(systemName: line.checked == true ? "checkmark.square.fill" : "square")
          .font(.title3)
          .foregroundStyle(line.checked == true ? Color.primary : .secondary)
          .frame(width: 22, height: firstLineHeight)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(line.checked == true ? "Mark not done" : "Mark done")
      .contextMenu { blockMenu }
    case .toggle:
      Button {
        withAnimation(.snappy) { document.toggleOpen(line.id) }
      } label: {
        Image(systemName: "arrowtriangle.right.fill")
          .font(.caption)
          .rotationEffect(.degrees(line.open == false ? 0 : 90))
          .foregroundStyle(.secondary)
          .frame(width: 22, height: firstLineHeight)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(line.open == false ? "Open toggle" : "Close toggle")
      .contextMenu { blockMenu }
    default:
      EmptyView()
    }
  }

  @ViewBuilder
  private var content: some View {
    switch line.kind {
    case .divider:
      Divider()
        .frame(maxWidth: .infinity)
        .frame(height: 22)
        .contextMenu { blockMenu }
    case .page:
      pageLink
    default:
      if let media = line.media {
        PaperMediaRow(media: media).id(media.file).contextMenu { blockMenu }
      } else {
        PaperTextView(line: line, document: document)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) { placeholder }
        .padding(.leading, line.kind == .quote ? 14 : 0)
        .overlay(alignment: .leading) {
          if line.kind == .quote {
            RoundedRectangle(cornerRadius: 1.5).fill(.primary).frame(width: 3)
          }
        }
      }
    }
  }

  @ViewBuilder
  private var placeholder: some View {
    if line.text.isEmpty, let prompt {
      Text(prompt)
        .font(.system(line.kind.paperTextStyle, weight: line.kind.paperIsBold ? .bold : .regular))
        .foregroundStyle(.tertiary)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  /// What an empty block says: the block kind for headings always, and
  /// while edited, how to reach the block menu.
  private var prompt: String? {
    let editing = document.focusedLineID == line.id
    switch line.kind {
    case .heading1, .heading2, .heading3, .heading4: return line.kind.paperTitle
    case .text: return editing || document.lines.count == 1 ? "Type / for commands or @ for mentions" : nil
    case .todo: return editing ? "Type / for commands or @ for mentions" : nil
    case .toggle: return editing ? "Toggle" : nil
    case .quote: return editing ? "Quote" : nil
    default: return editing ? "List" : nil
    }
  }

  @ViewBuilder
  private var pageLink: some View {
    let linked = document.library.page(line.text)
    Button {
      if linked != nil { onOpenPage(line.text) }
    } label: {
      HStack(spacing: 0) {
        HStack(spacing: 6) {
          PaperPageIcon(icon: linked?.icon)
          Text(linked?.title ?? "Deleted page")
            .font(.body.weight(.medium))
            .foregroundStyle(linked == nil ? .secondary : .primary)
            .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.alightRaised)
        )
        Spacer(minLength: 0)
      }
      .frame(minHeight: firstLineHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu { blockMenu }
  }

  private var numberLabel: String {
    let number = number ?? 1
    switch line.depth % 3 {
    case 1: return PaperListNumbering.letters(number) + "."
    case 2: return PaperListNumbering.roman(number) + "."
    default: return "\(number)."
    }
  }

  // MARK: Menu

  @ViewBuilder
  private var blockMenu: some View {
    PaperBlockActions(lineIDs: [line.id], document: document, onTurnInto: {
      onMenu(PaperBlockMenuRequest(lineID: line.id, mode: .turnInto))
    })
  }

  private func toggleSelected() {
    if isSelected { document.selection.remove(line.id) } else { document.selection.insert(line.id) }
  }
}

/// On touch, a block in selection mode is dragged by the whole row, as the
/// Mac drags it by its handle (PAPER.md, Selecting and moving blocks).
private struct PaperTouchBlockDrag: ViewModifier {
  let line: PaperLine
  let isEnabled: Bool

  func body(content: Content) -> some View {
    #if os(macOS)
      content
    #else
      if isEnabled {
        content.draggable(PaperDragItem.block(line.id)) {
          Label(PaperInlineMarkdown.plainText(line.text).prefix(40), systemImage: line.kind.paperSymbol)
            .padding(8)
        }
      } else {
        content
      }
    #endif
  }
}

/// How nested numbered lists count: 1., a., i. (PAPER.md, Blocks).
enum PaperListNumbering {
  static func letters(_ number: Int) -> String {
    var number = max(1, number)
    var result = ""
    while number > 0 {
      number -= 1
      result = String(UnicodeScalar(UInt8(97 + number % 26))) + result
      number /= 26
    }
    return result
  }

  static func roman(_ number: Int) -> String {
    let numerals: [(Int, String)] = [
      (1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"),
      (9, "ix"), (5, "v"), (4, "iv"), (1, "i"),
    ]
    var number = max(1, number)
    var result = ""
    for (value, numeral) in numerals {
      while number >= value {
        result += numeral
        number -= value
      }
    }
    return result
  }
}
