#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// File access HSR grants to one operation, rooted at its selected Work folder.
public struct HSRFileSystem: Sendable {
  public let root: URL
  /// Checked while a host operation walks or scans the folder; when it reads
  /// true the operation stops with ``HSRFileError/cancelled``, so a stopped
  /// script's file-system work ends instead of running on. Only a host sets
  /// it; inside a script it always reads false.
  private let isCancelled: @Sendable () -> Bool

  public init(root: URL) {
    self.init(root: root) { false }
  }

  public init(root: URL, isCancelled: @escaping @Sendable () -> Bool) {
    self.root = root.standardizedFileURL.resolvingSymlinksInPath()
    self.isCancelled = isCancelled
  }

  /// Stops the operation when the run it serves has been cancelled.
  private func checkCancelled() throws {
    if isCancelled() { throw HSRFileError.cancelled }
  }

  /// Reads a UTF-8 file relative to the selected folder.
  public func read(_ path: String, on machine: String? = nil) throws -> String {
    if let machine { return try Self.remote("files.read", HSRFileRequest(path: path), on: machine) }
    return try String(contentsOf: url(path), encoding: .utf8)
  }

  /// Writes UTF-8 text, creating parent folders, relative to the selected folder.
  public func write(_ text: String, to path: String, on machine: String? = nil) throws {
    if let machine {
      let _: Bool = try Self.remote("files.write", HSRFileRequest(path: path, text: text), on: machine)
      return
    }
    let file = try url(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try revalidate(file)
    #if os(WASI)
      try Data(text.utf8).write(to: file)
    #else
    try Data(text.utf8).write(to: file, options: [.atomic])
    #endif
  }

  /// Lists one folder, directories first, with `/` after directory names.
  public func list(_ path: String = ".", on machine: String? = nil) throws -> [String] {
    if let machine { return try Self.remote("files.list", HSRFileRequest(path: path), on: machine) }
    // Path-based calls only: they are what FoundationEssentials has.
    let directory = try url(path, allowRoot: true)
    let names = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
    let entries = try names.map { name in
      (entry: name, directory: try Self.isDirectory(directory.appending(path: name)))
    }
    let sorted = entries.sorted { left, right in
      if left.directory != right.directory { return left.directory }
      return left.entry.lowercased() < right.entry.lowercased()
    }
    return sorted.map { $0.directory ? $0.entry + "/" : $0.entry }
  }

  /// Deletes a file, never a directory.
  public func delete(_ path: String, on machine: String? = nil) throws {
    if let machine {
      let _: Bool = try Self.remote("files.delete", HSRFileRequest(path: path), on: machine)
      return
    }
    let file = try url(path)
    guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else {
      throw HSRFileError.missing(path)
    }
    guard !(try Self.isDirectory(file)) else { throw HSRFileError.isDirectory(path) }
    try revalidate(file)
    try FileManager.default.removeItem(at: file)
  }

  /// Searches text files on the host, without spending WebAssembly fuel on
  /// directory traversal, decoding or matching.
  ///
  /// Paths in results are relative to the Work folder. `glob` patterns are
  /// matched against paths relative to `in`; a pattern without `/` matches a
  /// filename at any depth. An empty `glob` searches every file. Literal
  /// matching is the default; regular expressions are evaluated per line.
  /// When `caseSensitive` is nil, uppercase letters in the pattern enable
  /// case-sensitive matching, otherwise matching is case-insensitive.
  /// `total` counts matching lines, or matching files when `filesOnly` is
  /// true. In `filesOnly` mode, each returned entry describes the file's
  /// first matching line. `maxResults` caps returned matches while the host
  /// continues scanning to compute the exact total. Match and context lines are clipped
  /// to 200 characters. Context is limited to 100 lines on either side.
  ///
  /// Invalid UTF-8 files are skipped. Symlinks resolving outside the Work
  /// folder are skipped, and directory symlink cycles are not followed twice.
  public func search(
    _ pattern: String,
    in path: String = ".",
    glob: [String] = [],
    regex: Bool = false,
    caseSensitive: Bool? = nil,
    context: Int = 0,
    maxResults: Int = 50,
    filesOnly: Bool = false,
    on machine: String? = nil
  ) throws -> HSRSearchResult {
    let request = HSRFileSearchRequest(
      pattern: pattern, path: path, glob: glob, regex: regex,
      caseSensitive: caseSensitive, context: context, maxResults: maxResults, filesOnly: filesOnly)
    #if os(WASI)
      return try Self.remote("files.search", request, on: machine)
    #else
      if machine != nil { return try Self.remote("files.search", request, on: machine) }
      return try performSearch(request)
    #endif
  }

  /// Finds files by name using a glob, with results relative to the Work
  /// folder. The glob is matched against paths relative to `in`; a pattern
  /// without `/` matches a filename at any depth. `*`, `?`, character classes
  /// and `**` are supported. Symlinks resolving outside Work are skipped.
  ///
  /// - Parameter glob: The filename glob to match, such as `**/*.swift`.
  /// - Parameter path: The folder to search, relative to Work.
  public func find(_ glob: String, in path: String = ".", on machine: String? = nil) throws -> [String] {
    let request = HSRFileFindRequest(glob: glob, path: path)
    #if os(WASI)
      return try Self.remote("files.find", request, on: machine)
    #else
      if machine != nil { return try Self.remote("files.find", request, on: machine) }
      return try performFind(request)
    #endif
  }

  /// One file operation on another machine, run by its host in the
  /// conversation's Work folder there (PLUGIN_ARCHITECTURE.md, Calls on
  /// another machine).
  private static func remote<Request: Encodable, Response: Decodable>(
    _ operation: String, _ request: Request, on machine: String? = nil
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "HSR", operation: operation, request: request, on: machine, as: Response.self)
  }

  /// Runs a file operation another machine forwarded here, against this
  /// file system; answers the JSON of its result.
  func serve(_ operation: String, _ payload: Data) throws -> Data {
    try checkCancelled()
    let request = try JSONDecoder().decode(HSRFileRequest.self, from: payload)
    switch operation {
    case "files.read": return try JSONEncoder().encode(try read(request.path))
    case "files.write":
      try write(request.text ?? "", to: request.path)
      return try JSONEncoder().encode(true)
    case "files.list": return try JSONEncoder().encode(try list(request.path))
    case "files.delete":
      try delete(request.path)
      return try JSONEncoder().encode(true)
    case "files.search":
      #if os(WASI)
        throw HSRFileError.unsupported(operation)
      #else
        let search = try JSONDecoder().decode(HSRFileSearchRequest.self, from: payload)
        return try JSONEncoder().encode(try performSearch(search))
      #endif
    case "files.find":
      #if os(WASI)
        throw HSRFileError.unsupported(operation)
      #else
        let search = try JSONDecoder().decode(HSRFileFindRequest.self, from: payload)
        return try JSONEncoder().encode(try performFind(search))
      #endif
    default: throw HSRFileError.unsupported(operation)
    }
  }

  #if !os(WASI)
    private static let maximumSearchResultBytes = 512 * 1024
    /// How often a file's line scan checks the run's cancellation: often
    /// enough that a stopped run ends promptly, rare enough to cost nothing.
    private static let cancellationCheckLines = 8192

    private func performSearch(_ request: HSRFileSearchRequest) throws -> HSRSearchResult {
      guard !request.pattern.isEmpty else { throw HSRFileError.invalidSearchOption("The search pattern must not be empty.") }
      guard request.context >= 0 && request.context <= 100 else {
        throw HSRFileError.invalidSearchOption("context must be between 0 and 100 lines.")
      }
      guard request.maxResults >= 0 else {
        throw HSRFileError.invalidSearchOption("maxResults must be zero or greater.")
      }

      let caseSensitive = request.caseSensitive ?? request.pattern.unicodeScalars.contains {
        CharacterSet.uppercaseLetters.contains($0)
      }
      let pattern = try HSRSearchPattern(request.pattern, regex: request.regex, caseSensitive: caseSensitive)
      let globs = try request.glob.map { try HSRFileGlob($0) }
      let searchRoot = try url(request.path, allowRoot: true)
      guard FileManager.default.fileExists(atPath: searchRoot.path(percentEncoded: false)) else {
        throw HSRFileError.missing(request.path)
      }
      let files = try filesToSearch(at: searchRoot)
      var matches: [HSRMatch] = []
      var total = 0
      var encodedSize = 256
      var canStoreMore = true

      for file in files {
        try checkCancelled()
        let relativeToSearch = relativePath(file, to: searchRoot)
        guard globs.isEmpty || globs.contains(where: { $0.matches(relativeToSearch) }) else { continue }
        let data = try Data(contentsOf: file)
        guard let contents = String(data: data, encoding: .utf8) else { continue }
        let searchableLines = Self.lines(contents)

        for index in searchableLines.indices {
          // A stopped run may not finish one huge file either.
          if index % Self.cancellationCheckLines == 0 { try checkCancelled() }
          guard pattern.matches(searchableLines[index]) else { continue }
          total += 1
          if matches.count < request.maxResults && canStoreMore {
            let start = max(0, index - request.context)
            let end = min(searchableLines.count, index + request.context + 1)
            let match = HSRMatch(
              path: pathInsideWork(file),
              line: index + 1,
              text: Self.clipped(searchableLines[index]),
              before: searchableLines[start..<index].map(Self.clipped),
              after: searchableLines[(index + 1)..<end].map(Self.clipped))
            let matchSize = try JSONEncoder().encode(match).count
            if encodedSize + matchSize + 2 <= Self.maximumSearchResultBytes {
              matches.append(match)
              encodedSize += matchSize + 1
            } else {
              canStoreMore = false
            }
          }
          if request.filesOnly { break }
        }
      }
      return HSRSearchResult(matches: matches, total: total, truncated: total > matches.count)
    }

    private func performFind(_ request: HSRFileFindRequest) throws -> [String] {
      let glob = try HSRFileGlob(request.glob)
      let searchRoot = try url(request.path, allowRoot: true)
      guard FileManager.default.fileExists(atPath: searchRoot.path(percentEncoded: false)) else {
        throw HSRFileError.missing(request.path)
      }
      let target = resolved(searchRoot)
      guard try Self.isDirectory(target) else { throw HSRFileError.notDirectory(request.path) }
      return try filesToSearch(at: searchRoot)
        .filter { glob.matches(relativePath($0, to: searchRoot)) }
        .map(pathInsideWork)
    }

    private func filesToSearch(at searchRoot: URL) throws -> [URL] {
      let target = resolved(searchRoot)
      guard isWithin(target) else { throw HSRFileError.outsideFolder(searchRoot.path(percentEncoded: false)) }
      if try Self.isDirectory(target) {
        var visited = Set<String>()
        var files: [URL] = []
        try collectFiles(in: searchRoot, visited: &visited, files: &files)
        return files.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
      }
      guard try Self.isRegularFile(target) else {
        throw HSRFileError.notFile(searchRoot.path(percentEncoded: false))
      }
      return [searchRoot]
    }

    private func collectFiles(in directory: URL, visited: inout Set<String>, files: inout [URL]) throws {
      try checkCancelled()
      let target = resolved(directory)
      guard isWithin(target) else { return }
      guard visited.insert(normalizedPath(target)).inserted else { return }
      let names = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
        .sorted { left, right in
          let leftKey = left.lowercased()
          let rightKey = right.lowercased()
          return leftKey == rightKey ? left < right : leftKey < rightKey
        }
      for name in names {
        try checkCancelled()
        let child = directory.appending(path: name)
        let childTarget = resolved(child)
        // A Work symlink may point outside its capability root.
        guard isWithin(childTarget) else { continue }
        if try Self.isDirectory(childTarget) {
          try collectFiles(in: child, visited: &visited, files: &files)
        } else if try Self.isRegularFile(childTarget) {
          files.append(child)
        }
      }
    }

    private func relativePath(_ file: URL, to base: URL) -> String {
      let filePath = file.standardizedFileURL.path(percentEncoded: false)
      let basePath = base.standardizedFileURL.path(percentEncoded: false)
      if filePath == basePath { return file.lastPathComponent }
      let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
      return String(filePath.dropFirst(prefix.count))
    }

    private func pathInsideWork(_ file: URL) -> String {
      let filePath = file.standardizedFileURL.path(percentEncoded: false)
      let rootPath = normalizedPath(root)
      if filePath == rootPath { return file.lastPathComponent }
      let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
      return String(filePath.dropFirst(prefix.count))
    }

    private static func lines(_ contents: String) -> [String] {
      guard !contents.isEmpty else { return [] }
      var lines = contents.components(separatedBy: "\n")
      if lines.last == "" { lines.removeLast() }
      return lines.map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
    }

    private static func clipped(_ line: String) -> String {
      guard line.count > 200 else { return line }
      return String(line.prefix(199)) + "…"
    }

    private static func isRegularFile(_ url: URL) throws -> Bool {
      let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
      return attributes[.type] as? FileAttributeType == .typeRegular
    }
  #endif

  /// Whether `url` is a directory, from its attributes.
  private static func isDirectory(_ url: URL) throws -> Bool {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    return attributes[.type] as? FileAttributeType == .typeDirectory
  }

  func url(_ path: String, allowRoot: Bool = false) throws -> URL {
    guard !path.isEmpty || allowRoot,
          !path.hasPrefix("/"), !path.hasPrefix("~"), !path.utf8.contains(0) else {
      throw HSRFileError.invalidPath(path)
    }
    let file = root.appending(path: path).standardizedFileURL
    guard isWithin(resolved(file)) else { throw HSRFileError.outsideFolder(path) }
    return file
  }

  func revalidate(_ file: URL) throws {
    guard isWithin(resolved(file.standardizedFileURL)) else {
      throw HSRFileError.outsideFolder(file.lastPathComponent)
    }
  }

  private func resolved(_ file: URL) -> URL {
    var current = file
    var suffix: [String] = []
    while !FileManager.default.fileExists(atPath: current.path(percentEncoded: false)), normalizedPath(current) != normalizedPath(root) {
      suffix.insert(current.lastPathComponent, at: 0)
      current = current.deletingLastPathComponent()
    }
    var result = current.resolvingSymlinksInPath()
    for component in suffix { result.append(path: component) }
    return result.standardizedFileURL
  }

  private func isWithin(_ candidate: URL) -> Bool {
    let rootPath = normalizedPath(root)
    let candidatePath = normalizedPath(candidate)
    return candidatePath == rootPath || candidatePath.hasPrefix(rootPath + "/")
  }

  private func normalizedPath(_ url: URL) -> String {
    let path = url.path(percentEncoded: false)
    return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
  }
}

/// A file operation sent to another machine: its path and, for a write, the text.
struct HSRFileRequest: Codable, Sendable {
  var path: String
  var text: String?
}

struct HSRFileSearchRequest: Codable, Sendable {
  var pattern: String
  var path: String
  var glob: [String]
  var regex: Bool
  var caseSensitive: Bool?
  var context: Int
  var maxResults: Int
  var filesOnly: Bool
}

struct HSRFileFindRequest: Codable, Sendable {
  var glob: String
  var path: String
}

/// One matching line returned by ``HSRFileSystem/search(_:in:glob:regex:caseSensitive:context:maxResults:filesOnly:on:)``.
public struct HSRMatch: Codable, Sendable, Equatable, CustomStringConvertible {
  /// The path relative to the selected Work folder.
  public let path: String
  /// The one-based line number of the match.
  public let line: Int
  /// The matching line, clipped to about 200 characters.
  public let text: String
  /// Up to the requested number of preceding lines, in file order.
  public let before: [String]
  /// Up to the requested number of following lines, in file order.
  public let after: [String]

  public init(path: String, line: Int, text: String, before: [String] = [], after: [String] = []) {
    self.path = path
    self.line = line
    self.text = text
    self.before = before
    self.after = after
  }

  public var description: String {
    let firstContextLine = line - before.count
    let preceding = before.enumerated().map { "\(path):\(firstContextLine + $0.offset): \($0.element)" }
    let following = after.enumerated().map { "\(path):\(line + $0.offset + 1): \($0.element)" }
    return (preceding + ["\(path):\(line): \(text)"] + following).joined(separator: "\n")
  }
}

/// The matching lines returned by a host-side HSR file search.
public struct HSRSearchResult: Codable, Sendable, Equatable, CustomStringConvertible {
  /// Returned matches, capped by `maxResults` and the HSR response size limit.
  public let matches: [HSRMatch]
  /// Exact matching-line count, or matching-file count when `filesOnly` is true.
  public let total: Int
  /// Whether one or more matches were omitted from `matches`.
  public let truncated: Bool

  public init(matches: [HSRMatch], total: Int, truncated: Bool) {
    self.matches = matches
    self.total = total
    self.truncated = truncated
  }

  public var description: String {
    let summary = "\(matches.count) of \(total) matches" + (truncated ? " (truncated)" : "")
    return ([summary] + matches.map(\.description)).joined(separator: "\n")
  }
}

#if !os(WASI)
  private struct HSRSearchPattern {
    private let literal: String
    private let options: String.CompareOptions
    private let regularExpression: NSRegularExpression?

    init(_ pattern: String, regex: Bool, caseSensitive: Bool) throws {
      literal = pattern
      options = caseSensitive ? [] : [.caseInsensitive]
      regularExpression = regex
        ? try NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        : nil
    }

    func matches(_ line: String) -> Bool {
      if let regularExpression {
        return regularExpression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
      }
      return line.range(of: literal, options: options) != nil
    }
  }

  private struct HSRFileGlob {
    private let expression: NSRegularExpression
    private let matchesBasename: Bool

    init(_ pattern: String) throws {
      guard !pattern.isEmpty else { throw HSRFileError.invalidGlob(pattern) }
      matchesBasename = !pattern.contains("/")
      expression = try NSRegularExpression(pattern: Self.expression(for: pattern))
    }

    func matches(_ path: String) -> Bool {
      let candidate = matchesBasename ? (path.split(separator: "/").last.map(String.init) ?? path) : path
      return expression.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil
    }

    private static func expression(for pattern: String) -> String {
      let characters = Array(pattern)
      var result = "^"
      var index = 0
      while index < characters.count {
        switch characters[index] {
        case "*":
          if index + 1 < characters.count && characters[index + 1] == "*" {
            index += 2
            while index < characters.count && characters[index] == "*" { index += 1 }
            if index < characters.count && characters[index] == "/" {
              result += "(?:.*/)?"
              index += 1
            } else {
              result += ".*"
            }
          } else {
            result += "[^/]*"
            index += 1
          }
        case "?":
          result += "[^/]"
          index += 1
        case "[":
          if let close = characters[(index + 1)...].firstIndex(of: "]"), close > index + 1 {
            let contents = String(characters[(index + 1)..<close])
            let negated = contents.first == "!" || contents.first == "^"
            let members = negated ? String(contents.dropFirst()) : contents
            let escaped = members.replacingOccurrences(of: "\\", with: "\\\\")
            result += "(?=[^/])[" + (negated ? "^" : "") + escaped + "]"
            index = close + 1
          } else {
            result += "\\["
            index += 1
          }
        default:
          result += NSRegularExpression.escapedPattern(for: String(characters[index]))
          index += 1
        }
      }
      return result + "$"
    }
  }
#endif

/// A failure from a scoped HSR file operation.
public enum HSRFileError: Error, Equatable, Sendable, LocalizedError {
  case invalidPath(String)
  case outsideFolder(String)
  case missing(String)
  case isDirectory(String)
  case unsupported(String)
  case notDirectory(String)
  case notFile(String)
  case invalidSearchOption(String)
  case invalidGlob(String)
  /// The run the operation served was stopped.
  case cancelled

  public var errorDescription: String? {
    switch self {
    case .unsupported(let operation): "\(operation) is not a file operation."
    case .invalidPath(let path): "Use a relative path inside the Work folder: \(path)"
    case .outsideFolder(let path): "The path resolves outside the Work folder: \(path)"
    case .missing(let path): "There is no file at \(path)."
    case .isDirectory(let path): "\(path) is a folder; only files are deleted."
    case .notDirectory(let path): "Expected a folder at \(path)."
    case .notFile(let path): "Expected a regular file or folder at \(path)."
    case .invalidSearchOption(let message): message
    case .invalidGlob(let pattern): "The glob must not be empty: \(pattern)"
    case .cancelled: "The file operation was cancelled."
    }
  }
}
