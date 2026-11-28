#if !os(WASI)
  import Foundation

  /// One entry of a folder, as a host-side search or find walk lists it:
  /// its name and what kind of item it is, read with the listing itself so
  /// that no entry costs a lookup of its own.
  ///
  /// On Darwin and glibc the listing is `readdir`, whose entries carry their
  /// type; it is several times faster than Foundation's listing, which
  /// builds a URL and a property cache per entry. Everywhere else, Windows
  /// included, Foundation lists the folder with the same properties
  /// prefetched.
  struct HSRDirectoryEntry: Sendable {
    /// What kind of item an entry is, without following a symlink.
    enum Kind: Sendable {
      case directory
      case regularFile
      case symbolicLink
      /// A socket, device, pipe or anything else a search never reads.
      case other
    }

    /// The entry's name inside its folder.
    let name: String
    /// What the entry is; a symlink is reported as one, not as its target.
    let kind: Kind

    /// The entries of the folder at `path`, in no particular order, without
    /// `.` and `..`.
    static func entries(inDirectory path: String) throws -> [HSRDirectoryEntry] {
      #if canImport(Darwin) || canImport(Glibc)
        try readdirEntries(path)
      #else
        try foundationEntries(path)
      #endif
    }

    #if canImport(Darwin) || canImport(Glibc)
      private static func readdirEntries(_ path: String) throws -> [HSRDirectoryEntry] {
        guard let directory = opendir(path) else {
          throw HSRFileAccessError(operation: "opening the folder", path: path, reason: String(cString: strerror(errno)))
        }
        var entries: [HSRDirectoryEntry] = []
        var listingFailure: (any Error)?
        do {
          errno = 0
          while let entry = readdir(directory) {
            let name = withUnsafeMutablePointer(to: &entry.pointee.d_name) { field in
              field.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: field.pointee)) {
                String(cString: $0)
              }
            }
            if name == "." || name == ".." { continue }
            entries.append(HSRDirectoryEntry(name: name, kind: try kind(of: entry.pointee.d_type, named: name, in: path)))
          }
          if errno != 0 {
            throw HSRFileAccessError(operation: "listing the folder", path: path, reason: String(cString: strerror(errno)))
          }
        } catch {
          listingFailure = error
        }
        let closeFailed = closedir(directory) != 0
        let closeReason = closeFailed ? String(cString: strerror(errno)) : ""
        if let listingFailure {
          throw HSRCleanup.error(after: listingFailure, doing: "closing the folder \(path)") {
            if closeFailed { throw HSRFileAccessError(operation: "closing the folder", path: path, reason: closeReason) }
          }
        }
        if closeFailed { throw HSRFileAccessError(operation: "closing the folder", path: path, reason: closeReason) }
        return entries
      }

      /// The kind `readdir` reported, or, on a file system that does not
      /// report kinds, the kind the item's attributes give.
      private static func kind(of type: UInt8, named name: String, in folder: String) throws -> Kind {
        switch type {
        case UInt8(DT_DIR): return .directory
        case UInt8(DT_REG): return .regularFile
        case UInt8(DT_LNK): return .symbolicLink
        case UInt8(DT_UNKNOWN):
          let path = folder.hasSuffix("/") ? folder + name : folder + "/" + name
          switch try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType {
          case .typeDirectory?: return .directory
          case .typeRegular?: return .regularFile
          case .typeSymbolicLink?: return .symbolicLink
          default: return .other
          }
        default: return .other
        }
      }
    #else
      private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]

      private static func foundationEntries(_ path: String) throws -> [HSRDirectoryEntry] {
        try FileManager.default.contentsOfDirectory(
          at: URL(filePath: path, directoryHint: .isDirectory), includingPropertiesForKeys: keys
        ).map { url in
          let values = try url.resourceValues(forKeys: Set(keys))
          let kind: Kind =
            if values.isSymbolicLink == true { .symbolicLink }
            else if values.isDirectory == true { .directory }
            else if values.isRegularFile == true { .regularFile }
            else { .other }
          return HSRDirectoryEntry(name: url.lastPathComponent, kind: kind)
        }
      }
    #endif
  }
#endif
