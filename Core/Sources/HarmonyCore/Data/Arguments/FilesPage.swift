/// The answer of `harmony-files` with ``FilesQuery`` arguments.
public struct FilesPage: Codable, Sendable, Equatable {
  /// The page's files, newest first.
  public var files: [FileRecord]
  /// Whether more files match than the page holds.
  public var more: Bool

  public init(files: [FileRecord], more: Bool) {
    self.files = files
    self.more = more
  }
}
