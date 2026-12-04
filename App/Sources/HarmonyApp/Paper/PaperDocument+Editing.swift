import HarmonyClient
import Foundation
import HarmonyCore

/// Editing a block's text: typing, Return, Backspace at the start, the
/// Markdown shortcuts and moving between blocks (PAPER.md, Editing).
extension PaperDocument {
  func index(of lineID: String) -> Int? { lines.firstIndex { $0.id == lineID } }

  /// Takes the text a block's view now shows, as Markdown, and applies a
  /// Markdown shortcut typed at its start.
  func updateText(_ lineID: String, markdown: String) {
    guard let index = index(of: lineID), lines[index].text != markdown else { return }
    let plain = PaperInlineMarkdown.plainText(markdown)
    if lines[index].kind == .text, PaperMarkdownShortcut.isDivider(plain) {
      change {
        lines[index] = lines[index].turned(into: .divider)
        let next = PaperLine(id: newBlockID(), kind: .text, depth: lines[index].depth)
        lines.insert(next, at: index + 1)
        focus(.line(next.id), caret: .start)
      }
      return
    }
    if lines[index].kind == .text, let shortcut = PaperMarkdownShortcut.match(plain) {
      change {
        lines[index] = lines[index].turned(into: shortcut.kind)
        lines[index].text = PaperMarkdownShortcut.dropping(shortcut.length, from: markdown)
      }
      focus(.line(lineID), caret: .start)
      return
    }
    change(typingIn: lineID) { lines[index].text = markdown }
  }

  /// Return: splits the block at the cursor, `before` staying and `after`
  /// moving to a new block below.
  func split(_ lineID: String, before: String, after: String) {
    guard let index = index(of: lineID) else { return }
    let line = lines[index]
    let continues: Set<PageBlockKind> = [.bulleted, .numbered, .todo, .toggle]
    // Return in an empty list item ends the list: outdent, then plain text.
    if before.isEmpty, after.isEmpty, continues.contains(line.kind) || line.kind == .quote {
      change {
        if line.depth > 0 {
          for nested in PaperOutline.subtree(at: index, in: lines) { lines[nested].depth -= 1 }
        } else {
          lines[index] = line.turned(into: .text)
        }
      }
      focus(.line(lineID), caret: .start)
      return
    }
    let kind = continues.contains(line.kind) ? line.kind : PageBlockKind.text
    // At the very start, an empty block opens above and the text stays put.
    if before.isEmpty, !after.isEmpty {
      change {
        lines.insert(PaperLine(id: newBlockID(), kind: kind, depth: line.depth).turned(into: kind), at: index)
      }
      focus(.line(lineID), caret: .start)
      return
    }
    let subtree = PaperOutline.subtree(at: index, in: lines)
    let opensInside = subtree.count > 1 && line.kind.holdsChildren && line.open != false
    var next = PaperLine(id: newBlockID(), kind: kind, text: after, depth: opensInside ? line.depth + 1 : line.depth)
      .turned(into: kind)
    if kind == .text, line.kind.holdsChildren, !opensInside { next.depth = line.depth }
    change {
      lines[index].text = before
      lines.insert(next, at: opensInside ? index + 1 : subtree.upperBound)
    }
    focus(.line(next.id), caret: .start)
  }

  /// Pasted text of several lines: the first joins the cursor's block, the
  /// rest become text blocks below it, the last followed by `after`.
  func paste(_ lineID: String, before: String, pasted: [String], after: String) {
    guard let index = index(of: lineID), let first = pasted.first else { return }
    let depth = lines[index].depth
    var inserted: [PaperLine] = pasted.dropFirst().map {
      PaperLine(id: newBlockID(), kind: .text, text: escapedMarkdown($0), depth: depth)
    }
    if !inserted.isEmpty { inserted[inserted.count - 1].text += after }
    change {
      lines[index].text = before + escapedMarkdown(first) + (inserted.isEmpty ? after : "")
      lines.insert(contentsOf: inserted, at: index + 1)
    }
    if let last = inserted.last { focus(.line(last.id), caret: .end) }
  }

  private func escapedMarkdown(_ text: String) -> String {
    PaperInlineMarkdown.markdown([PaperInlineMarkdown.Run(text: text, styles: [], link: nil)])
  }

  /// Backspace at the start of a block (PAPER.md, Editing).
  func backspaceAtStart(_ lineID: String) {
    guard let index = index(of: lineID) else { return }
    let line = lines[index]
    if line.kind != .text {
      change { lines[index] = line.turned(into: .text) }
      focus(.line(lineID), caret: .start)
      return
    }
    guard index > 0 else {
      focus(.title, caret: .end)
      return
    }
    let above = index - 1
    let previous = lines[above]
    if !previous.isTextual {
      // A divider or page link above goes; the block stays.
      change { lines.remove(at: above) }
      deleteReferencedPages([previous])
      focus(.line(lineID), caret: .start)
      return
    }
    // The block above that shows: a closed toggle's hidden children do not.
    let target = PaperOutline.visibleIndices(of: lines).last { $0 < index } ?? above
    guard lines[target].isTextual else {
      let removedLine = lines[target]
      change { lines.remove(at: target) }
      deleteReferencedPages([removedLine])
      focus(.line(lineID), caret: .start)
      return
    }
    let joinAt = PaperInlineMarkdown.plainText(lines[target].text).utf16.count
    let targetID = lines[target].id
    change {
      lines[target].text += line.text
      lines.remove(at: index)
    }
    focus(.line(targetID), caret: line.text.isEmpty ? .end : .offset(joinAt))
  }

  /// Moves the keyboard to the block above `lineID` that takes text.
  func focusPrevious(from lineID: String) {
    guard let index = index(of: lineID) else { return }
    let visible = PaperOutline.visibleIndices(of: lines)
    if let above = visible.last(where: { $0 < index && lines[$0].isTextual }) {
      focus(.line(lines[above].id), caret: .end)
    } else {
      focus(.title, caret: .end)
    }
  }

  /// Moves the keyboard to the block below `lineID` that takes text.
  func focusNext(from lineID: String) {
    guard let index = index(of: lineID) else { return }
    let visible = PaperOutline.visibleIndices(of: lines)
    if let below = visible.first(where: { $0 > index && lines[$0].isTextual }) {
      focus(.line(lines[below].id), caret: .start)
    }
  }

  /// Return in the title: the first block takes the keyboard, a new text
  /// block when the page starts with none.
  func focusFirstBlock() {
    if let first = lines.first, first.isTextual {
      focus(.line(first.id), caret: .start)
    } else {
      let line = PaperLine(id: newBlockID(), kind: .text)
      change { lines.insert(line, at: 0) }
      focus(.line(line.id), caret: .start)
    }
  }

  /// A tap below the last block: an empty last text block takes the
  /// keyboard, else a new one is added for it.
  func focusEnd() {
    if let last = lines.last, last.kind == .text, last.text.isEmpty, last.depth == 0 {
      focus(.line(last.id), caret: .start)
      return
    }
    let line = PaperLine(id: newBlockID(), kind: .text)
    change { lines.append(line) }
    focus(.line(line.id), caret: .start)
  }

  func toggleChecked(_ lineID: String) {
    guard let index = index(of: lineID), lines[index].kind == .todo else { return }
    change { lines[index].checked = !(lines[index].checked ?? false) }
  }

  func toggleOpen(_ lineID: String) {
    guard let index = index(of: lineID), lines[index].kind == .toggle else { return }
    change { lines[index].open = !(lines[index].open ?? true) }
  }
}
