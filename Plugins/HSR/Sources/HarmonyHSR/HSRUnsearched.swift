// HSR script SDK: part of the HarmonyHSR module every Work script imports.

/// What a search passed over although it was asked to look there. When it is
/// not empty, a search without matches does not prove the text is absent.
public struct HSRUnsearched: Codable, Sendable, Equatable, CustomStringConvertible {
  /// How many folders and files of one kind are named.
  static let namedLimit = 20

  /// The folders and files that could not be read, each as its path in the
  /// Work folder and the system's reason; at most 20 of them.
  public private(set) var unreadable: [String] = []
  /// How many folders and files could not be read.
  public private(set) var unreadableTotal = 0
  /// How many files were passed over because their content is not on this
  /// disk, such as files a Cairn workspace has not downloaded.
  public private(set) var notOnDisk = 0
  /// Folders the search had no time left to look into, nearest to where it
  /// started; at most 20 of them.
  public private(set) var notListed: [String] = []
  /// How many folders the search had no time left to look into, without
  /// those inside them.
  public private(set) var notListedTotal = 0
  /// How many files it found but had no time left to read.
  public private(set) var notReached = 0

  public init() {}

  /// Whether the search looked into everything it was asked to.
  public var isEmpty: Bool {
    unreadableTotal == 0 && notOnDisk == 0 && notListedTotal == 0 && notReached == 0
  }

  mutating func addUnreadable(_ path: String, reason: String) {
    unreadableTotal += 1
    if unreadable.count < Self.namedLimit { unreadable.append("\(path): \(reason)") }
  }

  mutating func addNotOnDisk() { notOnDisk += 1 }

  mutating func addNotListed(_ path: String) {
    notListedTotal += 1
    if notListed.count < Self.namedLimit { notListed.append(path) }
  }

  mutating func addNotReached(files: Int) { notReached += files }

  public var description: String {
    var lines: [String] = []
    if unreadableTotal > 0 {
      let more = unreadableTotal > unreadable.count ? ", and \(unreadableTotal - unreadable.count) more" : ""
      lines.append("Not searched, could not be read: \(unreadable.joined(separator: "; "))\(more)")
    }
    if notOnDisk > 0 {
      lines.append("Not searched, content not downloaded to this computer: \(notOnDisk) files")
    }
    if notListedTotal > 0 {
      let more = notListedTotal > notListed.count ? ", and \(notListedTotal - notListed.count) more" : ""
      lines.append("Not searched, out of time: \(notListed.joined(separator: ", "))\(more). Search one of them with .in(_:)")
    }
    if notReached > 0 {
      lines.append("Not searched, out of time: \(notReached) more files. Narrow the search with .in(_:) or .glob(_:)")
    }
    return lines.joined(separator: "\n")
  }
}
