import Foundation

/// A run of markdown: prose for the selectable text, or a code block or
/// table that keeps its own layout.
enum MarkdownChunk: Equatable {
  case prose(String)
  case block(String)

  static func split(_ text: String) -> [MarkdownChunk] {
    var chunks: [MarkdownChunk] = []
    var prose: [Substring] = []
    var block: [Substring] = []
    var fence: String?

    func flushProse() {
      let joined = prose.joined(separator: "\n")
      if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        chunks.append(.prose(joined))
      }
      prose = []
    }
    func flushBlock() {
      if !block.isEmpty {
        chunks.append(.block(block.joined(separator: "\n")))
      }
      block = []
    }

    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if let open = fence {
        block.append(line)
        if trimmed.hasPrefix(open) && block.count > 1 {
          fence = nil
          flushBlock()
        }
        continue
      }
      if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        flushProse()
        flushBlock()
        fence = String(trimmed.prefix(3))
        block.append(line)
      } else if trimmed.hasPrefix("|") {
        flushProse()
        block.append(line)
      } else {
        flushBlock()
        prose.append(line)
      }
    }
    flushBlock()
    flushProse()
    return chunks
  }
}
