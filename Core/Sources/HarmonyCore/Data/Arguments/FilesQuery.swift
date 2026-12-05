/// Arguments of `harmony-files` (docs/DATA.md, Queries): one page of the
/// caller's files, newest first.
///
/// The Library asks for more as the person scrolls, by asking again with a
/// larger ``limit``: the page then still starts at the newest file, so order
/// and search hold across pages. Without arguments the query answers every
/// file, as clients before pages expect.
public struct FilesQuery: Codable, Sendable, Equatable {
  /// Which files a page holds.
  public enum Kind: String, Codable, Sendable {
    /// Pictures: a MIME type starting with `image/`.
    case images
    /// Everything that is not a picture.
    case documents
  }

  /// The most files one page may ask for.
  public static let maximumLimit = 2_000

  /// How many files, newest first.
  public var limit: Int
  /// Only pictures or only documents; nil for both.
  public var kind: Kind?
  /// Only files whose name matches this search (``TextSearch``); nil or
  /// blank for all.
  public var search: String?

  public init(limit: Int, kind: Kind? = nil, search: String? = nil) {
    self.limit = limit
    self.kind = kind
    self.search = search
  }

  /// Whether `file` belongs in the page.
  public func includes(_ file: FileRecord) -> Bool {
    guard file.previewState == nil else { return false }
    switch kind {
    case .images?: guard file.mimeType.hasPrefix("image/") else { return false }
    case .documents?: guard !file.mimeType.hasPrefix("image/") else { return false }
    case nil: break
    }
    return TextSearch(search ?? "").matches(file.filename)
  }
}
