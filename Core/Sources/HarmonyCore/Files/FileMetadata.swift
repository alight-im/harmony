/// What a `FileStore` knows about a stored object.
public struct FileMetadata: Sendable, Equatable {
  /// The size in bytes.
  public var size: Int64

  public init(size: Int64) { self.size = size }
}
