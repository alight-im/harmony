/// What Parallel's search and extract endpoints answer: the sources found,
/// and the pages that could not be read.
struct ParallelResults: Decodable, Sendable {
  struct Source: Decodable, Sendable {
    var url: String?
    var title: String?
    var publishDate: String?
    var excerpts: [String]?
    var fullContent: String?

    enum CodingKeys: String, CodingKey {
      case url, title, excerpts
      case publishDate = "publish_date"
      case fullContent = "full_content"
    }
  }

  struct Failure: Decodable, Sendable {
    var url: String?
  }

  var results: [Source]
  var errors: [Failure]?

  /// The sources as the model reads them: numbered, with title, address,
  /// date and the text found, then the pages that could not be read.
  func text(full: Bool) -> String {
    var out = ""
    for (index, source) in results.enumerated() {
      let url = source.url ?? ""
      let title = source.title.flatMap { $0.isEmpty ? nil : $0 } ?? url
      out += "[\(index + 1)] \(title)\n\(url)"
      if let date = source.publishDate { out += " (\(date))" }
      out += "\n"
      if full, let content = source.fullContent {
        out += content + "\n"
      } else {
        for excerpt in source.excerpts ?? [] { out += excerpt + "\n" }
      }
      out += "\n"
    }
    for failure in errors ?? [] {
      if let url = failure.url { out += "Could not read \(url)\n" }
    }
    return out.isEmpty ? "Nothing found." : out
  }
}
