import Foundation
import Testing

@testable import HarmonyClient

@Suite("Source markers")
struct SourceMarkersTests {
  private let sources: [Int: WebSource]

  init() throws {
    var sources: [Int: WebSource] = [:]
    for (id, address) in [(1, "https://www.arxiv.org/abs/1"), (2, "https://acm.org/a"), (3, "https://arxiv.org/abs/3")] {
      sources[id] = WebSource(id: id, title: "Page", url: try #require(URL(string: address)))
    }
    self.sources = sources
  }

  private func linked(_ text: String) -> String { SourceMarkers.linked(text, sources: sources) }

  @Test("markers side by side become one group of links named after their sites")
  func group() {
    let expected = "Found ([arxiv.org](<https://www.arxiv.org/abs/1>), [acm.org](<https://acm.org/a>))."
    #expect(linked("Found [1][2].") == expected)
    #expect(linked("Found[1, 2].") == expected)
    #expect(linked("Found [1] [2].") == expected)
  }

  @Test("a second page of a site is told apart, and the same page shows once")
  func sameSite() {
    #expect(linked("[1][3][1]") == "([arxiv.org](<https://www.arxiv.org/abs/1>), [arxiv.org 2](<https://arxiv.org/abs/3>))")
  }

  @Test("code, links, images, tasks and unknown numbers stay as written", arguments: [
    "`a[1]`", "```\na[1]\n```", "```\na[1]", "``a`[1]``", "[1](https://a.example)", "[1]: https://a.example",
    "![1]", "\\[1]", "- [ ] task", "see [9]", "[1][9]", "[1", "[words]", "[2026]",
  ])
  func untouched(_ text: String) {
    #expect(linked(text) == text)
  }

  @Test("marks nothing closes do not hide what follows")
  func loneMarks() {
    #expect(linked("a ` b ~ [2]") == "a ` b ~ ([acm.org](<https://acm.org/a>))")
  }

  @Test("text without sources stays as written")
  func noSources() {
    #expect(SourceMarkers.linked("Found [1].", sources: [:]) == "Found [1].")
  }
}
