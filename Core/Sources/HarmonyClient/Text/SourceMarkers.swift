import Foundation

/// Links the source numbers a model writes in its text, such as `[1][2]` or
/// `[1, 2]`, to the sources they stand for. Models are asked for links on
/// their words; some copy the numbers of the search result instead.
public enum SourceMarkers {
  /// `markdown` with every marker of a known source replaced by a link named
  /// after its site: `(arxiv.org, acm.org)`. Code, links and numbers of no
  /// known source stay as written.
  public static func linked(_ markdown: String, sources: [Int: WebSource]) -> String {
    guard !sources.isEmpty, markdown.contains("[") else { return markdown }
    var out = ""
    var rest = markdown[...]
    while let character = rest.first {
      if character == "`" || character == "~" {
        out += takeCode(from: &rest, fence: character)
      } else if character == "\\" {
        out += rest.prefix(2)
        rest = rest.dropFirst(2)
      } else if character == "[", out.last != "!", let group = markers(at: rest),
        let links = links(to: group.numbers, sources: sources)
      {
        if let last = out.last, !last.isWhitespace, last != "(" { out += " " }
        out += "(\(links))"
        rest = group.rest
      } else {
        out.append(character)
        rest = rest.dropFirst()
      }
    }
    return out
  }

  /// The code that starts here, up to and with the same run of marks. Marks
  /// that nothing closes are text, except a fence, which is still being written.
  private static func takeCode(from rest: inout Substring, fence: Character) -> Substring {
    let marks = rest.prefix { $0 == fence }
    let inside = rest.dropFirst(marks.count)
    guard fence == "`" || marks.count >= 3 else {
      rest = inside
      return marks
    }
    var search = inside
    while let start = search.firstIndex(of: fence) {
      let run = search[start...].prefix { $0 == fence }
      if run.count == marks.count {
        let code = rest[rest.startIndex..<run.endIndex]
        rest = rest[run.endIndex...]
        return code
      }
      search = search[run.endIndex...]
    }
    let code = marks.count >= 3 ? rest : marks
    rest = rest[code.endIndex...]
    return code
  }

  /// The markers that stand here side by side, unless the last one is the
  /// words of a link or names one.
  private static func markers(at text: Substring) -> (numbers: [Int], rest: Substring)? {
    var numbers: [Int] = []
    var rest = text
    while rest.first == "[", let close = rest.firstIndex(of: "]") {
      let inside = rest[rest.index(after: rest.startIndex)..<close].split(separator: ",", omittingEmptySubsequences: false)
      let found = inside.compactMap { part -> Int? in
        let digits = part.drop { $0 == " " }
        return (1...2).contains(digits.count) && digits.allSatisfy(\.isASCII) ? Int(digits) : nil
      }
      guard found.count == inside.count else { break }
      numbers += found
      rest = rest[rest.index(after: close)...]
      let next = rest.drop { $0 == " " }
      if next.first == "[" { rest = next }
    }
    guard !numbers.isEmpty, rest.first != "(", rest.first != ":" else { return nil }
    return (numbers, rest)
  }

  /// Links to the sources of `numbers`, each once; nil when one is unknown.
  private static func links(to numbers: [Int], sources: [Int: WebSource]) -> String? {
    var seen: Set<String> = []
    var perSite: [String: Int] = [:]
    var links: [String] = []
    for number in numbers {
      guard let source = sources[number] else { return nil }
      let address = source.url.absoluteString
      guard seen.insert(address).inserted else { continue }
      let count = perSite[source.site, default: 0] + 1
      perSite[source.site] = count
      links.append("[\(source.site)\(count > 1 ? " \(count)" : "")](<\(address)>)")
    }
    return links.joined(separator: ", ")
  }
}
