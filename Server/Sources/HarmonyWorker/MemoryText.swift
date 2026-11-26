/// Text rules the memory engine shares with V1: page ids, secret detection
/// and the word matching `search_memories` ranks by.
enum MemoryText {
  /// `text` as a page id: lower-case letters and digits joined by single
  /// dashes, at most 60 characters.
  static func slug(_ text: String) -> String {
    let parts = text.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
    var slug = String(parts.joined(separator: "-").prefix(60))
    while slug.hasSuffix("-") { slug.removeLast() }
    return slug
  }

  /// Whether `text` looks like it holds a secret or a credential, which
  /// memory never keeps.
  static func looksSecret(_ text: String) -> Bool {
    let lowered = text.lowercased()
    return ["sk-", "ghp_", "xoxb-", "akia", "-----begin", "password:", "password=", "api_key", "api key:", "secret_key", "bearer "]
      .contains { lowered.contains($0) }
  }

  /// The lower-cased words of `text` longer than two letters.
  static func words(_ text: String) -> [String] {
    text.lowercased()
      .split { !$0.isLetter && !$0.isNumber }
      .map(String.init)
      .filter { $0.count > 2 }
  }

  /// How many of `terms` appear in `text`.
  static func score(_ terms: [String], _ text: String) -> Int {
    let text = text.lowercased()
    return terms.count { text.contains($0) }
  }
}
