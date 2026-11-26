import Foundation

/// A V1 attachment blob waiting to be stored: a file in the source store.
struct BlobSource: Sendable {
  /// The file in the V1 store.
  var url: URL
  /// Its size in bytes.
  var size: Int64
  /// Names it in reports.
  var label: String
}
