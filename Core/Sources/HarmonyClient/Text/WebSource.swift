import Foundation

/// One numbered source of a `web_search` or `web_fetch` result, as the
/// worker writes them: `[n] title`, then the address and an optional date.
public struct WebSource: Identifiable, Equatable, Sendable {
  public var id: Int
  public var title: String
  public var url: URL

  public init(id: Int, title: String, url: URL) {
    self.id = id
    self.title = title
    self.url = url
  }

  /// The site without `www.`, such as `apple.com`.
  public var site: String {
    let host = url.host() ?? url.absoluteString
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// The site's own icon, fetched from the site itself.
  public var iconURL: URL? {
    guard let scheme = url.scheme, let host = url.host() else { return nil }
    return URL(string: "\(scheme)://\(host)/favicon.ico")
  }

  /// Every source in a web tool's output; empty when it has none.
  public static func parse(_ output: String) -> [WebSource] {
    let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
    var sources: [WebSource] = []
    for (index, line) in lines.enumerated() where line.hasPrefix("[") {
      guard let close = line.firstIndex(of: "]"),
            let number = Int(line[line.index(after: line.startIndex)..<close]),
            index + 1 < lines.count else { continue }
      let address = lines[index + 1].split(separator: " ").first.map(String.init) ?? ""
      guard let url = URL(string: address), url.scheme?.hasPrefix("http") == true else { continue }
      let title = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
      sources.append(WebSource(id: number, title: title.isEmpty ? address : title, url: url))
    }
    return sources
  }
}
