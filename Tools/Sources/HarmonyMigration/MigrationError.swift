import Foundation

/// Why a migration run could not start or finish.
public enum MigrationError: Error, LocalizedError, Equatable {
  /// The source directory has no V1 store (`store/`).
  case noStore(URL)
  /// The target is inside the source, which the migration never writes to.
  case targetInsideSource(URL)
  /// The V2 database lacks a table (verification of a database that was never imported into).
  case missingTable(String)
  /// Cleaning up after a failed run failed too: what failed, then the failure that came first.
  case cleanupFailed(String, after: String)

  public var errorDescription: String? {
    switch self {
    case .noStore(let url): "\(url.path) has no store directory: it is not a V1 .harmony directory."
    case .targetInsideSource(let url): "\(url.path) is inside the source directory; the migration never writes there."
    case .missingTable(let name): "the V2 database has no \(name) table."
    case .cleanupFailed(let what, let failure): "\(failure) (cleaning up failed too: \(what))"
    }
  }
}
