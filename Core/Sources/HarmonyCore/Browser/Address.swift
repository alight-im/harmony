import Foundation

/// Addresses the browser can persist or hand to a web renderer.
public enum BrowserAddress {
  /// Start page with search and the Harmony composer.
  public static let start = "harmony://newtab"
  /// Settings in a browser tab.
  public static let settings = "harmony://settings"
  /// The account's tab archive.
  public static let archive = "harmony://archive"

  /// Internal routes never go to a renderer.
  public static func internalPage(_ address: String) -> Bool {
    address == start || address == settings || address == archive
  }

  /// Refuses unrecognized schemes and addresses containing credentials.
  public static func permits(_ address: String) -> Bool {
    if internalPage(address) { return true }
    guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return false }
    return true
  }

  /// Resolves an address or web search without submitting explicit unsupported URLs as searches.
  public static func resolve(_ input: String) -> String? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if internalPage(text) { return text }
    if text.contains("://") {
      guard permits(text), let url = URL(string: text) else { return nil }
      return url.absoluteString
    }
    if !text.contains(where: \.isWhitespace), let url = URL(string: "https://" + text),
      let host = url.host, host.contains(".") || host == "localhost" || host.contains(":") {
      return permits(url.absoluteString) ? url.absoluteString : nil
    }
    if let scheme = URL(string: text)?.scheme, !scheme.isEmpty { return nil }
    var parts = URLComponents()
    parts.scheme = "https"
    parts.host = "www.google.com"
    parts.path = "/search"
    parts.queryItems = [URLQueryItem(name: "q", value: text)]
    return parts.url?.absoluteString
  }

  /// A label until a renderer supplies the page title.
  public static func title(_ address: String) -> String {
    switch address {
    case start: "New Tab"
    case settings: "Settings"
    case archive: "Archive"
    default: URL(string: address)?.host ?? address
    }
  }
}
