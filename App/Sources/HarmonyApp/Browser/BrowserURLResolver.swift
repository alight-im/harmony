import Foundation

/// Turns address-field text into the URL it navigates to.
///
/// The resolver follows Safari's address-field contract: a complete URL is a
/// URL, text that looks like a host is HTTPS, and everything else is a web
/// search. Safari's default search provider is Google; a provider setting is
/// not part of phase 1.
enum BrowserURLResolver {
  /// Resolves `input`, or returns nil for empty text.
  static func resolve(_ input: String) -> URL? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }

    if let internalURL = URL(string: text), internalURL.scheme?.lowercased() == "harmony" {
      return internalURL
    }

    if let url = URL(string: text), let scheme = url.scheme, !scheme.isEmpty, url.host != nil {
      return url
    }

    if isHost(text), let url = URL(string: "https://\(text)") {
      return url
    }

    var components = URLComponents()
    components.scheme = "https"
    components.host = "www.google.com"
    components.path = "/search"
    components.queryItems = [URLQueryItem(name: "q", value: text)]
    return components.url
  }

  /// Whether unschemed text reads as a host rather than as search text.
  private static func isHost(_ text: String) -> Bool {
    guard !text.containsWhitespace, !text.hasPrefix("/") else { return false }
    guard let host = URLComponents(string: "https://\(text)")?.host else { return false }
    return host.contains(".") || host == "localhost" || host.contains(":")
  }
}

private extension String {
  /// Whether the string holds whitespace anywhere.
  var containsWhitespace: Bool {
    contains { $0.isWhitespace }
  }
}
