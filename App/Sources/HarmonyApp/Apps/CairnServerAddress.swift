import Foundation

/// Validates a server address before handing it to the embedded browser.
enum CairnServerAddress {
  static func url(from address: String) -> URL? {
    let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let components = URLComponents(string: text),
      let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
      let host = components.host, !host.isEmpty,
      components.user == nil, components.password == nil else { return nil }
    return components.url
  }
}
