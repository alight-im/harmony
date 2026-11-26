/// Why a `FileStore` call failed.
public enum FileStoreError: Error, Equatable, CustomStringConvertible {
  /// No object has this key.
  case notFound(FileKey)
  /// The backend failed; `reason` is its own words.
  case backend(String)

  public var description: String {
    switch self {
    case .notFound(let key): "no file stored under \(key)"
    case .backend(let reason): reason
    }
  }
}
