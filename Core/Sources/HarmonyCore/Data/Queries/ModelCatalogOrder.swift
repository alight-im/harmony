import Foundation
import ModelBoard

/// The server's catalog order. Numeric comparison puts 6.10 ahead of 6.2,
/// and equal versions keep the declaration order of their variants.
public enum ModelCatalogOrder {
  public static let newestFirst: [Model] = ModelCatalog.all.sorted {
    $0.identity.version.compare($1.identity.version, options: .numeric) == .orderedDescending
  }
}
