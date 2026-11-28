/// One file a change touches, with its unified diff (docs/REVIEW.md).
public struct ChangedFile: Codable, Sendable, Hashable {
  /// What the change does to the file.
  public enum Status: String, Codable, Sendable, Hashable {
    case added
    case modified
    case deleted
    case renamed
  }

  /// The file's path after the change, relative and `/`-separated.
  public var path: String
  public var status: Status
  /// For a renamed file, its path before the change; nil otherwise.
  public var previousPath: String?
  /// The unified diff hunks (`@@ … @@` and their lines); nil for a binary file.
  public var patch: String?

  public init(path: String, status: Status, previousPath: String? = nil, patch: String?) {
    self.path = path
    self.status = status
    self.previousPath = previousPath
    self.patch = patch
  }

  /// The number of lines the file has after the change, as far as the patch
  /// shows it: the end of its last hunk on the new side. Nil without a patch.
  public var lastPatchedLine: Int? {
    guard let patch else { return nil }
    var last: Int?
    for line in patch.split(separator: "\n", omittingEmptySubsequences: false) where line.hasPrefix("@@") {
      // `@@ -a,b +c,d @@`: the new side starts at c and spans d lines.
      guard let plus = line.split(separator: " ").first(where: { $0.hasPrefix("+") }) else { continue }
      let numbers = plus.dropFirst().split(separator: ",")
      guard let start = numbers.first.flatMap({ Int($0) }) else { continue }
      let count = numbers.count > 1 ? Int(numbers[1]) ?? 1 : 1
      last = max(last ?? 0, start + max(count, 1) - 1)
    }
    return last
  }
}
