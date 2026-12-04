import HarmonyClient
import Foundation
import HarmonyCore

/// Changing a page's blocks as blocks: inserting, turning into another
/// kind, moving, indenting, duplicating and deleting, each one undo step
/// (PAPER.md, Block menu; Selecting and moving blocks).
extension PaperDocument {
  /// Turns `lineID` into `kind`, keeping its text.
  func turn(_ lineID: String, into kind: PageBlockKind) {
    guard let index = index(of: lineID), lines[index].kind != kind else { return }
    change { lines[index] = lines[index].turned(into: kind) }
    if lines[index].isTextual { focus(.line(lineID), caret: .end) }
  }

  /// Turns several blocks into `kind`.
  func turn(_ lineIDs: Set<String>, into kind: PageBlockKind) {
    change {
      for index in lines.indices where lineIDs.contains(lines[index].id) {
        lines[index] = lines[index].turned(into: kind)
      }
    }
  }

  /// The block menu's choice for the block being edited (PAPER.md, Block
  /// menu): an empty text block, or one being turned, becomes `kind`;
  /// otherwise a new `kind` block goes below it. Answers the block now of
  /// that kind.
  @discardableResult
  func place(_ kind: PageBlockKind, at lineID: String?, turning: Bool) -> String {
    if let lineID, let index = index(of: lineID),
      turning || (lines[index].kind == .text && lines[index].text.isEmpty)
    {
      change { lines[index] = lines[index].turned(into: kind) }
      if kind == .divider { addTextLine(after: lineID) } else if lines[index].isTextual { focus(.line(lineID), caret: .end) }
      return lineID
    }
    let line = PaperLine(id: newBlockID(), kind: kind).turned(into: kind)
    insert(line, after: lineID)
    if line.isTextual { focus(.line(line.id), caret: .start) }
    if kind == .divider { addTextLine(after: line.id) }
    return line.id
  }

  /// Adds an empty text block after `lineID`'s block and its children.
  private func addTextLine(after lineID: String) {
    let line = PaperLine(id: newBlockID(), kind: .text)
    insert(line, after: lineID)
    focus(.line(line.id), caret: .start)
  }

  /// Inserts `line` after `lineID`'s block and its children, at its depth;
  /// at the end of the page when `lineID` is nil.
  func insert(_ line: PaperLine, after lineID: String?) {
    var line = line
    change {
      if let lineID, let index = index(of: lineID) {
        line.depth = lines[index].depth
        lines.insert(line, at: PaperOutline.subtree(at: index, in: lines).upperBound)
      } else {
        line.depth = 0
        lines.append(line)
      }
    }
  }

  /// A link to `page` (a child page just made) in place of an empty text
  /// block at `lineID`, or after it.
  func insertPageLink(to page: String, at lineID: String?) {
    let link = PaperLine(id: newBlockID(), kind: .page, text: page)
    if let lineID, let index = index(of: lineID), lines[index].kind == .text, lines[index].text.isEmpty {
      change {
        lines[index] = PaperLine(id: lines[index].id, kind: .page, text: page, depth: lines[index].depth)
      }
    } else {
      insert(link, after: lineID)
    }
  }

  /// Deletes blocks with what is nested under them. Deleting a sub-page
  /// reference deletes the referenced child page as well.
  func delete(_ lineIDs: Set<String>) {
    guard !lineIDs.isEmpty else { return }
    let firstIndex = lines.firstIndex { lineIDs.contains($0.id) }
    var removedLines: [PaperLine] = []
    change {
      var removed = IndexSet()
      for index in lines.indices where lineIDs.contains(lines[index].id) {
        removed.insert(integersIn: PaperOutline.subtree(at: index, in: lines))
      }
      removedLines = removed.map { lines[$0] }
      lines = lines.indices.filter { !removed.contains($0) }.map { lines[$0] }
    }
    deleteReferencedPages(removedLines)
    selection.subtract(lineIDs)
    if let firstIndex {
      let visible = PaperOutline.visibleIndices(of: lines)
      if let above = visible.last(where: { $0 < firstIndex && lines[$0].isTextual }) {
        focus(.line(lines[above].id), caret: .end)
      }
    }
  }

  /// Deletes child pages whose `.page` reference blocks were removed from this page.
  func deleteReferencedPages(_ removedLines: [PaperLine]) {
    let childIDs = Set(removedLines.filter { $0.kind == .page }.map(\.text))
    guard !childIDs.isEmpty else { return }
    let library = library
    let parentID = pageID
    let children = childIDs.compactMap { library.page($0) }.filter { $0.parent == parentID }
    guard !children.isEmpty else { return }
    Task {
      for child in children {
        await library.delete(child)
      }
    }
  }

  /// Copies blocks, with what is nested under them and new ids, each after
  /// its original.
  func duplicate(_ lineIDs: Set<String>) {
    change {
      var index = 0
      while index < lines.count {
        let range = PaperOutline.subtree(at: index, in: lines)
        guard lineIDs.contains(lines[index].id) else {
          index += 1
          continue
        }
        let copies = lines[range].map { line in
          var copy = line
          copy.id = newBlockID()
          return copy
        }
        lines.insert(contentsOf: copies, at: range.upperBound)
        index = range.upperBound + copies.count
      }
    }
  }

  /// Moves a block, with its children, above its previous sibling.
  func moveUp(_ lineID: String) {
    guard let index = index(of: lineID) else { return }
    let depth = lines[index].depth
    guard let sibling = lines[..<index].lastIndex(where: { $0.depth <= depth }), lines[sibling].depth == depth else {
      return
    }
    change {
      let range = PaperOutline.subtree(at: index, in: lines)
      let moved = Array(lines[range])
      lines.removeSubrange(range)
      lines.insert(contentsOf: moved, at: sibling)
    }
  }

  /// Moves a block, with its children, below its next sibling.
  func moveDown(_ lineID: String) {
    guard let index = index(of: lineID) else { return }
    let range = PaperOutline.subtree(at: index, in: lines)
    guard range.upperBound < lines.count, lines[range.upperBound].depth == lines[index].depth else { return }
    let siblingRange = PaperOutline.subtree(at: range.upperBound, in: lines)
    change {
      let sibling = Array(lines[siblingRange])
      lines.removeSubrange(siblingRange)
      lines.insert(contentsOf: sibling, at: range.lowerBound)
    }
  }

  /// Nests blocks one level deeper, under the block above, when it takes
  /// children (docs/PAGES.md).
  func indent(_ lineIDs: Set<String>) {
    shiftDepth(of: lineIDs, by: 1)
  }

  /// Moves blocks one level out.
  func outdent(_ lineIDs: Set<String>) {
    shiftDepth(of: lineIDs, by: -1)
  }

  private func shiftDepth(of lineIDs: Set<String>, by delta: Int) {
    var shifted = lines
    var index = 0
    while index < shifted.count {
      guard lineIDs.contains(shifted[index].id) else {
        index += 1
        continue
      }
      let range = PaperOutline.subtree(at: index, in: shifted)
      guard shifted[index].depth + delta >= 0 else {
        index = range.upperBound
        continue
      }
      for nested in range { shifted[nested].depth += delta }
      index = range.upperBound
    }
    let normalized = PaperOutline.normalized(shifted)
    guard normalized != lines else { return }
    let focused = focusedLineID
    change { lines = normalized }
    if let focused { focus(.line(focused), caret: .end) }
  }

  /// Moves a dragged block, with its children, to just under `targetID`:
  /// as its first child when it shows children, else after it at its depth;
  /// to the top of the page when `targetID` is nil (PAPER.md, Selecting
  /// and moving blocks).
  func move(_ lineID: String, below targetID: String?) {
    guard lineID != targetID, let index = index(of: lineID) else { return }
    let range = PaperOutline.subtree(at: index, in: lines)
    if let targetID, let target = self.index(of: targetID), range.contains(target) { return }
    change {
      var moved = Array(lines[range])
      lines.removeSubrange(range)
      let insertion: Int
      let depth: Int
      if let targetID, let target = self.index(of: targetID) {
        let targetRange = PaperOutline.subtree(at: target, in: lines)
        let showsChildren = targetRange.count > 1 && lines[target].open != false
        insertion = showsChildren ? target + 1 : targetRange.upperBound
        depth = showsChildren ? lines[target].depth + 1 : lines[target].depth
      } else {
        insertion = 0
        depth = 0
      }
      let delta = depth - moved[0].depth
      for offset in moved.indices { moved[offset].depth += delta }
      lines.insert(contentsOf: moved, at: insertion)
    }
  }

  /// The page's blocks as Markdown, for Copy as Markdown.
  func markdown(of lineIDs: Set<String>? = nil, pageTitles: (String) -> String?) -> String {
    let chosen = lines.indices.filter { lineIDs?.contains(lines[$0].id) ?? true }
    var included = IndexSet()
    for index in chosen { included.insert(integersIn: PaperOutline.subtree(at: index, in: lines)) }
    let numbers = PaperOutline.numbers(of: lines)
    let base = included.map { lines[$0].depth }.min() ?? 0
    var result: [String] = lineIDs == nil ? ["# \(title)", ""] : []
    for index in included {
      let line = lines[index]
      let indent = String(repeating: "  ", count: max(0, line.depth - base))
      let text = line.text
      switch line.kind {
      case .text: result.append(indent + text)
      case .heading1: result.append("# " + text)
      case .heading2: result.append("## " + text)
      case .heading3: result.append("### " + text)
      case .heading4: result.append("#### " + text)
      case .bulleted, .toggle: result.append(indent + "- " + text)
      case .numbered: result.append(indent + "\(numbers[line.id] ?? 1). " + text)
      case .todo: result.append(indent + (line.checked == true ? "- [x] " : "- [ ] ") + text)
      case .quote: result.append(indent + "> " + text)
      case .divider: result.append("---")
      case .page: result.append(indent + "[\(pageTitles(text) ?? "Untitled")](paper://\(text))")
      }
    }
    return result.joined(separator: "\n")
  }
}
