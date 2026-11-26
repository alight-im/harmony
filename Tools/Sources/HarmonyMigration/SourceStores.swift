import Foundation

/// The V1 stores in a data directory, and the account each belongs to.
struct SourceStores {
  /// One store with its owner.
  struct Entry {
    var store: LegacyStore
    var owner: String
    var isRoot: Bool
    /// A `users/<owner>` store beside the root store: the owner's data is
    /// in `store/`, and this one is an early leftover, kept in the backup only.
    var isLeftover = false
  }

  /// The root store, then each `users/<id>` store in name order.
  ///
  /// - Throws: `MigrationError.noStore` when `source/store` is not a directory.
  static func find(in source: URL, owner: String) throws -> [Entry] {
    let manager = FileManager.default
    let root = source.appending(path: "store", directoryHint: .isDirectory)
    var isDirectory: ObjCBool = false
    guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
      throw MigrationError.noStore(source)
    }
    var entries = [Entry(store: LegacyStore(directory: root, label: "store"), owner: owner, isRoot: true)]
    let users = source.appending(path: "users", directoryHint: .isDirectory)
    // A store without a `users/` folder has no leftover stores.
    let names = manager.fileExists(atPath: users.path) ? try manager.contentsOfDirectory(atPath: users.path) : []
    for name in names.sorted() {
      let directory = users.appending(path: name, directoryHint: .isDirectory)
      guard manager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
      entries.append(
        Entry(
          store: LegacyStore(directory: directory, label: "users/\(name)"), owner: name, isRoot: false,
          isLeftover: name == owner))
    }
    return entries
  }
}
