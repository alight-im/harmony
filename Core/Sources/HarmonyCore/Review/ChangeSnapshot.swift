import Foundation

/// One revision of a change, whole: what reviewers read (docs/REVIEW.md,
/// Harmony's model of a change).
public struct ChangeSnapshot: Codable, Sendable, Hashable {
  /// The most patch text a snapshot holds: 4 MiB.
  public static let maximumPatchBytes = 4 * 1024 * 1024
  /// The most files a snapshot holds.
  public static let maximumFiles = 2_000

  public var reference: ChangeReference
  /// The revision reviewed: `3`, a commit.
  public var revision: String
  public var title: String
  public var description: String
  public var author: String
  /// What the change applies to: a sequence, a branch, a commit.
  public var base: String
  /// Where a person opens the change; nil when it has no page.
  public var url: String?
  public var files: [ChangedFile]

  public init(
    reference: ChangeReference, revision: String, title: String, description: String, author: String,
    base: String, url: String? = nil, files: [ChangedFile]
  ) {
    self.reference = reference
    self.revision = revision
    self.title = title
    self.description = description
    self.author = author
    self.base = base
    self.url = url
    self.files = files
  }

  /// Checks the limits and path rules every snapshot keeps.
  ///
  /// - Throws: ``ReviewRefusal`` naming the rule broken.
  public func validate() throws(ReviewRefusal) {
    guard !revision.isEmpty else { throw ReviewRefusal("The change has no revision.") }
    guard !files.isEmpty else { throw ReviewRefusal("The change touches no file.") }
    guard files.count <= Self.maximumFiles else {
      throw ReviewRefusal("The change is too large to review: \(files.count) files (at most \(Self.maximumFiles)).")
    }
    let bytes = files.reduce(0) { $0 + ($1.patch?.utf8.count ?? 0) }
    guard bytes <= Self.maximumPatchBytes else {
      throw ReviewRefusal("The change is too large to review: \(bytes) bytes of patches (at most 4 MiB).")
    }
    var seen: Set<String> = []
    for file in files {
      try Self.checkPath(file.path)
      if let previous = file.previousPath { try Self.checkPath(previous) }
      guard seen.insert(file.path).inserted else { throw ReviewRefusal("The change lists \(file.path) twice.") }
    }
  }

  /// The changed file at `path`, if the change touches it.
  public func file(at path: String) -> ChangedFile? { files.first { $0.path == path } }

  private static func checkPath(_ path: String) throws(ReviewRefusal) {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard !path.isEmpty, !path.hasPrefix("/"), !parts.contains(".."), !parts.contains(""), !path.contains("\\")
    else { throw ReviewRefusal("The change names a path a review cannot use: \(path)") }
  }
}
