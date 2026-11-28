import Foundation
import HarmonyCore

/// Converts between a page's tree of blocks and the flat lines Paper edits,
/// and keeps the lines a tree can be rebuilt from.
enum PaperOutline {
  /// The deepest depth a line may have: blocks nest at most
  /// ``PageRules/maximumDepth`` levels.
  static let maximumDepth = PageRules.maximumDepth - 1

  /// The blocks' lines, each block followed by its children.
  static func lines(of blocks: [PageBlock], depth: Int = 0) -> [PaperLine] {
    blocks.flatMap { block in
      [PaperLine(id: block.id, kind: block.kind, text: block.text, checked: block.checked, open: block.open, depth: depth)]
        + lines(of: block.children ?? [], depth: depth + 1)
    }
  }

  /// The tree of blocks `lines` describe, after ``normalized(_:)``.
  static func blocks(of lines: [PaperLine]) -> [PageBlock] {
    var index = 0
    return children(of: normalized(lines), at: 0, from: &index)
  }

  private static func children(of lines: [PaperLine], at depth: Int, from index: inout Int) -> [PageBlock] {
    var blocks: [PageBlock] = []
    while index < lines.count, lines[index].depth >= depth {
      let line = lines[index]
      index += 1
      var block = PageBlock(id: line.id, kind: line.kind, text: line.text, checked: line.checked, open: line.open)
      let nested = children(of: lines, at: depth + 1, from: &index)
      if !nested.isEmpty { block.children = nested }
      blocks.append(block)
    }
    return blocks
  }

  /// `lines` with every depth one a tree can hold: the first line at the
  /// top, and each line at most one deeper than the line above when that
  /// line takes children, else no deeper than it, never past
  /// ``maximumDepth``.
  static func normalized(_ lines: [PaperLine]) -> [PaperLine] {
    var result = lines
    for index in result.indices {
      let limit: Int
      if index == result.startIndex {
        limit = 0
      } else {
        let above = result[index - 1]
        limit = above.kind.holdsChildren ? above.depth + 1 : above.depth
      }
      result[index].depth = max(0, min(result[index].depth, limit, maximumDepth))
    }
    return result
  }

  /// The range of `index`'s line and the lines nested under it.
  static func subtree(at index: Int, in lines: [PaperLine]) -> Range<Int> {
    let depth = lines[index].depth
    var end = index + 1
    while end < lines.count, lines[end].depth > depth { end += 1 }
    return index..<end
  }

  /// The indices of the lines that show: a closed toggle hides the lines
  /// nested under it.
  static func visibleIndices(of lines: [PaperLine]) -> [Int] {
    var visible: [Int] = []
    var hiddenBelow: Int?
    for (index, line) in lines.enumerated() {
      if let depth = hiddenBelow {
        if line.depth > depth { continue }
        hiddenBelow = nil
      }
      visible.append(index)
      if line.kind == .toggle, line.open == false { hiddenBelow = line.depth }
    }
    return visible
  }

  /// The number each numbered line shows: consecutive numbered lines at the
  /// same depth under the same parent count up from 1.
  static func numbers(of lines: [PaperLine]) -> [String: Int] {
    var numbers: [String: Int] = [:]
    // The count running at each depth, reset when another kind interrupts it.
    var running: [Int: Int] = [:]
    for line in lines {
      for depth in running.keys where depth > line.depth { running[depth] = nil }
      if line.kind == .numbered {
        let number = (running[line.depth] ?? 0) + 1
        running[line.depth] = number
        numbers[line.id] = number
      } else {
        running[line.depth] = nil
      }
    }
    return numbers
  }
}
