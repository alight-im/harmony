/// `harmony-search`'s arguments: what the person typed.
///
/// Every word must appear in a message; the last one may be the start of a
/// word, unless the text ends in a space. Text in double quotes must appear
/// as written, words in that order (docs/DATA.md, Search).
public struct MessageSearchQuery: Codable, Sendable, Equatable {
  public var text: String
  public init(text: String) { self.text = text }
}
