/// The name of one object in a `FileStore`.
///
/// A key is one or more segments joined by `/`. A segment is 1 to 200
/// characters from `A-Z a-z 0-9 . _ - =` and does not start with `.`, so a key
/// is safe as a path in a directory, as an object name in a bucket, and as a
/// URL path, on every platform, and no two keys differ only by punctuation
/// that a backend might fold. A key is at most 512 characters.
public struct FileKey: Hashable, Sendable, CustomStringConvertible {
  /// Why a text is not a key.
  public enum Invalid: Error, Equatable {
    case empty
    case tooLong
    case badSegment(String)
  }

  /// The key as text, such as `files/user_2abc/6f1c…`.
  public let text: String

  /// The key's segments, in order.
  public var segments: [String] { text.split(separator: "/", omittingEmptySubsequences: false).map(String.init) }

  public var description: String { text }

  /// Checks `text` and makes a key of it.
  ///
  /// - Throws: `Invalid` when the text breaks the rules above.
  public init(_ text: String) throws {
    guard !text.isEmpty else { throw Invalid.empty }
    guard text.utf8.count <= 512 else { throw Invalid.tooLong }
    for segment in text.split(separator: "/", omittingEmptySubsequences: false) {
      guard Self.isValid(segment: segment) else { throw Invalid.badSegment(String(segment)) }
    }
    self.text = text
  }

  /// The key of a file an account stored: `files/<owner>/<file>`.
  ///
  /// Characters of `owner` outside `A-Z a-z 0-9 _ -` are written as `=` and the
  /// two hex digits of each UTF-8 byte, so any account id gives a valid key.
  ///
  /// - Throws: `Invalid` when `owner` or `file` is empty or `file` is not a valid segment.
  public static func file(owner: String, file: String) throws -> FileKey {
    try FileKey("files/\(escaped(owner))/\(file)")
  }

  private static func isValid(segment: Substring) -> Bool {
    guard !segment.isEmpty, segment.utf8.count <= 200, segment.first != "." else { return false }
    return segment.utf8.allSatisfy { isAllowed($0, escapes: true) }
  }

  private static func isAllowed(_ byte: UInt8, escapes: Bool) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
      UInt8(ascii: "_"), UInt8(ascii: "-"):
      true
    case UInt8(ascii: "."), UInt8(ascii: "="): escapes
    default: false
    }
  }

  private static func escaped(_ owner: String) -> String {
    var out = ""
    for byte in owner.utf8 {
      if isAllowed(byte, escapes: false) {
        out.unicodeScalars.append(Unicode.Scalar(byte))
      } else {
        let hex = String(byte, radix: 16, uppercase: true)
        out += "=" + (hex.count == 1 ? "0" : "") + hex
      }
    }
    return out
  }
}
