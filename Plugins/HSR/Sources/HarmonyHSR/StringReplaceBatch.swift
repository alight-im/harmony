// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One exact text replacement in a file inside the selected Work folder:
/// `find` and `replace`, the same words as every Harmony edit
/// (`patch_and_run_script`, V4A).
public struct HSRTextReplacement: Codable, Sendable, Equatable {
  public var path: String
  public var find: String
  public var replace: String
  /// The number of matches required before any file is changed.
  public var expectedOccurrences: Int

  public init(path: String, find: String, replace: String, expectedOccurrences: Int = 1) {
    self.path = path
    self.find = find
    self.replace = replace
    self.expectedOccurrences = expectedOccurrences
  }

  private enum CodingKeys: String, CodingKey { case path, find, replace, expectedOccurrences }
  /// The key older machines send for `replace`.
  private enum LegacyKeys: String, CodingKey { case replaceWith }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    path = try container.decode(String.self, forKey: .path)
    find = try container.decode(String.self, forKey: .find)
    expectedOccurrences = try container.decodeIfPresent(Int.self, forKey: .expectedOccurrences) ?? 1
    if let replace = try container.decodeIfPresent(String.self, forKey: .replace) {
      self.replace = replace
    } else {
      replace = try decoder.container(keyedBy: LegacyKeys.self).decode(String.self, forKey: .replaceWith)
    }
  }
}

/// The result for one path changed by a replacement batch.
public struct HSRReplacementResult: Codable, Sendable, Equatable {
  public var path: String
  public var replacements: Int

  public init(path: String, replacements: Int) {
    self.path = path
    self.replacements = replacements
  }
}

/// Applies one validated text replacement.
public enum StringReplace {
  /// Replaces exact text in one file, failing without writing when the text
  /// is not found the expected number of times.
  public static func apply(
    _ replacement: HSRTextReplacement, in files: HSRFileSystem = HSR.files, on machine: String? = nil
  ) throws -> HSRReplacementResult {
    try StringReplaceBatch.apply([replacement], in: files, on: machine)[0]
  }
}

/// Validates a complete replacement batch before writing any changed file.
public enum StringReplaceBatch {
  private struct Match {
    var range: Range<String.Index>
    var replacement: String
  }

  /// Applies several exact text replacements, checking every one before any
  /// file is written: if one fails, none changes.
  public static func apply(
    _ replacements: [HSRTextReplacement], in files: HSRFileSystem = HSR.files, on machine: String? = nil
  ) throws -> [HSRReplacementResult] {
    if machine != nil || HSRCallRecorder.isRecording {
      // Checked and written by that machine's host, all before any write there.
      return try HSRRemoteCall.call(
        plugin: "HSR", operation: "text.replace", request: replacements, on: machine,
        as: [HSRReplacementResult].self)
    }
    guard !replacements.isEmpty else { return [] }
    var originals: [String: String] = [:]
    var matches: [String: [Match]] = [:]

    for replacement in replacements {
      guard !replacement.find.isEmpty else { throw HSRReplacementError.emptySearch(replacement.path) }
      guard replacement.expectedOccurrences > 0 else {
        throw HSRReplacementError.invalidOccurrenceCount(replacement.path, replacement.expectedOccurrences)
      }
      let original = try originals[replacement.path] ?? files.read(replacement.path)
      originals[replacement.path] = original
      let ranges = occurrences(of: replacement.find, in: original)
      guard ranges.count == replacement.expectedOccurrences else {
        throw HSRReplacementError.matchCount(
          path: replacement.path, expected: replacement.expectedOccurrences, found: ranges.count)
      }
      matches[replacement.path, default: []] += ranges.map { Match(range: $0, replacement: replacement.replace) }
    }

    var changed: [String: String] = [:]
    for (path, fileMatches) in matches {
      let ordered = fileMatches.sorted { $0.range.lowerBound < $1.range.lowerBound }
      for pair in zip(ordered, ordered.dropFirst()) where pair.0.range.upperBound > pair.1.range.lowerBound {
        throw HSRReplacementError.overlappingMatches(path)
      }
      var text = try requireText(originals[path], path: path)
      for match in ordered.reversed() { text.replaceSubrange(match.range, with: match.replacement) }
      changed[path] = text
    }

    // All paths, match counts and overlaps have passed validation before this loop writes anything.
    for path in changed.keys.sorted() {
      guard let text = changed[path] else { continue }
      try files.write(text, to: path)
    }
    return matches.keys.sorted().map { path in
      HSRReplacementResult(path: path, replacements: matches[path]?.count ?? 0)
    }
  }

  private static func occurrences(of search: String, in text: String) -> [Range<String.Index>] {
    var found: [Range<String.Index>] = []
    var start = text.startIndex
    // The standard library's search: `range(of:range:)` is full Foundation's,
    // which scripts do not link (ICU).
    while let range = text[start...].firstRange(of: search) {
      found.append(range)
      start = range.upperBound
    }
    return found
  }

  private static func requireText(_ text: String?, path: String) throws -> String {
    guard let text else { throw HSRReplacementError.missingSource(path) }
    return text
  }
}

/// Why an HSR text replacement could not be applied.
public enum HSRReplacementError: Error, Equatable, Sendable, LocalizedError {
  case emptySearch(String)
  case invalidOccurrenceCount(String, Int)
  case matchCount(path: String, expected: Int, found: Int)
  case overlappingMatches(String)
  case missingSource(String)

  public var errorDescription: String? {
    switch self {
    case .emptySearch(let path): "The search text is empty in \(path)."
    case .invalidOccurrenceCount(let path, let count): "The expected match count must be positive in \(path), got \(count)."
    case .matchCount(let path, let expected, let found): "Expected \(expected) matches in \(path), found \(found); nothing changed."
    case .overlappingMatches(let path): "Replacement ranges overlap in \(path); nothing changed."
    case .missingSource(let path): "There is no source text for \(path)."
    }
  }
}
