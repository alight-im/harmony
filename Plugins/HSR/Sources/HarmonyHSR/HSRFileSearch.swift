// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// A text search of the Work folder (`HSR.files.search(pattern)`), set up
/// with modifiers in any order and performed by ``run()``:
///
///     try HSR.files.search("CargoHSR").in("apps/harmony-swift").glob("*.swift", "*.sh").limit(12).run()
///
/// Options are modifiers rather than labeled arguments so their order never
/// matters. Without modifiers it searches every text file of the Work folder
/// for the literal pattern, case-insensitively unless the pattern has an
/// uppercase letter, and returns at most 50 matching lines (`total` still
/// counts them all). Binary files (a NUL byte in their first 8 KB), invalid
/// UTF-8 and symlinks leaving the Work folder are skipped. Folders and files
/// that cannot be read, files whose content is not on this disk, and what 45
/// seconds were not enough for do not end the search: the result's
/// `unsearched` says what was passed over. Folders are looked into level by
/// level, so a search of a large folder covers what is near its top; name the
/// folder with ``in(_:)`` to cover it fully. Match and context lines are
/// clipped to 200 characters.
public struct HSRFileSearch: Sendable {
  let files: HSRFileSystem
  var request: HSRFileSearchRequest
  var machine: String?

  init(files: HSRFileSystem, pattern: String) {
    self.files = files
    request = HSRFileSearchRequest(
      pattern: pattern, path: ".", glob: [], regex: false, caseSensitive: nil, context: 0, maxResults: 50,
      filesOnly: false)
  }

  /// Searches only under `path`, relative to the Work folder.
  public func `in`(_ path: String) -> HSRFileSearch { with { $0.request.path = path } }

  /// Searches only files matching any of `patterns`, relative to the search
  /// folder; a pattern without `/` matches a file name at any depth.
  public func glob(_ patterns: String...) -> HSRFileSearch { with { $0.request.glob += patterns } }

  /// Treats the pattern as a regular expression, matched one line at a time.
  public func regex() -> HSRFileSearch { with { $0.request.regex = true } }

  /// Matches case exactly (`true`) or ignoring case (`false`), instead of
  /// deciding from the pattern's letters.
  public func caseSensitive(_ sensitive: Bool = true) -> HSRFileSearch {
    with { $0.request.caseSensitive = sensitive }
  }

  /// Returns `lines` lines around each match (at most 100 each side).
  public func context(_ lines: Int) -> HSRFileSearch { with { $0.request.context = lines } }

  /// Returns at most `count` matches; `total` still counts them all.
  public func limit(_ count: Int) -> HSRFileSearch { with { $0.request.maxResults = count } }

  /// Returns one entry per matching file (its first match), and counts
  /// files in `total`.
  public func filesOnly() -> HSRFileSearch { with { $0.request.filesOnly = true } }

  /// Searches the Work folder on another of the person's computers.
  public func on(_ machine: String) -> HSRFileSearch { with { $0.machine = machine } }

  /// Performs the search.
  public func run() throws -> HSRSearchResult {
    try files.runSearch(request, on: machine)
  }

  private func with(_ change: (inout HSRFileSearch) -> Void) -> HSRFileSearch {
    var copy = self
    change(&copy)
    return copy
  }
}
