// HSR script SDK: part of the HarmonyHSR module every Work script imports.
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
  /// Binary files (a NUL byte in their first 8 KB) and invalid UTF-8 files
  /// are skipped. Symlinks resolving outside the Work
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
    /// How many files ahead of the one being searched the system is asked to
    /// read (``HSRSearchFileReader/readAhead(atPath:)``).
    private static let readAheadFiles = 128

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
      let files = try filesToSearch(at: searchRoot, globs: request.glob)
      var matches: [HSRMatch] = []
      var total = 0
      var encodedSize = 256
      var canStoreMore = true

      let searched = globs.isEmpty ? files : files.filter { file in globs.contains { $0.matches(file.pathInSearch) } }
      for (index, file) in searched.enumerated() {
        try checkCancelled()
        // The system reads the files after this one while it is searched.
        if index == 0 {
          for next in searched.prefix(Self.readAheadFiles) { HSRSearchFileReader.readAhead(atPath: next.path) }
        } else if index + Self.readAheadFiles - 1 < searched.count {
          HSRSearchFileReader.readAhead(atPath: searched[index + Self.readAheadFiles - 1].path)
        }
        guard let data = try HSRSearchFileReader.searchableBytes(atPath: file.path),
              let found = try pattern.matchingLines(in: data, firstOnly: request.filesOnly, checkCancelled: checkCancelled)
        else { continue }
        let text = found.text
        for index in found.lines {
          total += 1
          guard matches.count < request.maxResults && canStoreMore else { continue }
          let start = max(0, index - request.context)
          let end = min(text.lineCount, index + request.context + 1)
          let match = HSRMatch(
            path: file.pathInWork,
            line: index + 1,
            text: Self.clipped(text.line(index)),
            before: (start..<index).map { Self.clipped(text.line($0)) },
            after: ((index + 1)..<end).map { Self.clipped(text.line($0)) })
          let matchSize = try JSONEncoder().encode(match).count
          if encodedSize + matchSize + 2 <= Self.maximumSearchResultBytes {
            matches.append(match)
            encodedSize += matchSize + 1
          } else {
            canStoreMore = false
          }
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
      return try filesToSearch(at: searchRoot, globs: [request.glob])
        .filter { glob.matches($0.pathInSearch) }
        .map(\.pathInWork)
    }

    /// Build output, dependency checkouts and VCS stores: a walk below the
    /// search root never descends into them, because one `.build` holds more
    /// files than the sources around it and made a search take minutes. A
    /// search rooted inside one still walks it, and a glob naming one of
    /// these folders opts back in.
    static let skippedDirectories: Set<String> = [
      ".build", ".git", ".cairn", ".swiftpm", ".bsp", "node_modules", "target",
      "DerivedData", ".gradle", "__pycache__", ".venv", ".next", "Pods",
    ]

    static func skipped(for globs: [String]) -> Set<String> {
      skippedDirectories.filter { name in !globs.contains { $0.contains(name) } }
    }

    /// Every regular file below `searchRoot`, sorted by path, or the file
    /// `searchRoot` names.
    private func filesToSearch(at searchRoot: URL, globs: [String] = []) throws -> [HSRWalkedFile] {
      let target = resolved(searchRoot)
      guard isWithin(target) else { throw HSRFileError.outsideFolder(searchRoot.path(percentEncoded: false)) }
      if try Self.isDirectory(target) {
        var visited = Set<String>()
        var files: [HSRWalkedFile] = []
        let searchPath = normalizedPath(searchRoot)
        // A folder URL's path may end in `/` already.
        let inWork = pathInsideWork(searchRoot)
        let folder = HSRWalkFolder(
          path: searchPath, resolvedPath: normalizedPath(target),
          pathInWork: searchPath == normalizedPath(root) ? "" : inWork.hasSuffix("/") ? inWork : inWork + "/",
          pathInSearch: "")
        try collectFiles(in: folder, skipping: Self.skipped(for: globs), visited: &visited, files: &files)
        return files.sorted { $0.pathInWork < $1.pathInWork }
      }
      guard try Self.isRegularFile(target) else {
        throw HSRFileError.notFile(searchRoot.path(percentEncoded: false))
      }
      return [HSRWalkedFile(
        path: searchRoot.path(percentEncoded: false), pathInWork: pathInsideWork(searchRoot),
        pathInSearch: relativePath(searchRoot, to: searchRoot))]
    }

    /// Adds the regular files below `folder` to `files`. Each folder is
    /// listed once with its entries' kinds (``HSRDirectoryEntry``), so only
    /// a symlink costs a lookup of its own: it is resolved, skipped when it
    /// leads outside the Work folder, and a directory reached twice is
    /// walked once. Entries are visited in case-insensitive name order, so
    /// which of two paths to one directory is walked never depends on the
    /// file system's listing order.
    private func collectFiles(
      in folder: HSRWalkFolder, skipping: Set<String>, visited: inout Set<String>, files: inout [HSRWalkedFile]
    ) throws {
      try checkCancelled()
      guard visited.insert(folder.resolvedPath).inserted else { return }
      let keyed: [(entry: HSRDirectoryEntry, key: String)] = try HSRDirectoryEntry.entries(inDirectory: folder.path)
        .map { entry in (entry, entry.name.lowercased()) }
      let entries = keyed.sorted { left, right in
        left.key == right.key ? left.entry.name < right.entry.name : left.key < right.key
      }.map(\.entry)
      for entry in entries {
        let name = entry.name
        // Plain-name check first: the skipped folders are never looked into.
        if skipping.contains(name) || (name.hasPrefix(".build-") && skipping.contains(".build")) { continue }
        let path = folder.path(of: name)
        let pathInWork = folder.pathInWork + name
        let pathInSearch = folder.pathInSearch + name
        switch entry.kind {
        case .symbolicLink:
          let childTarget = resolved(URL(filePath: path))
          // A Work symlink may point outside its capability root.
          guard isWithin(childTarget) else { continue }
          if try Self.isDirectory(childTarget) {
            try collectFiles(
              in: HSRWalkFolder(
                path: path, resolvedPath: normalizedPath(childTarget),
                pathInWork: pathInWork + "/", pathInSearch: pathInSearch + "/"),
              skipping: skipping, visited: &visited, files: &files)
          } else if try Self.isRegularFile(childTarget) {
            files.append(HSRWalkedFile(path: path, pathInWork: pathInWork, pathInSearch: pathInSearch))
          }
        case .directory:
          try collectFiles(
            in: HSRWalkFolder(
              path: path, resolvedPath: folder.resolvedPath(of: name),
              pathInWork: pathInWork + "/", pathInSearch: pathInSearch + "/"),
            skipping: skipping, visited: &visited, files: &files)
        case .regularFile:
          files.append(HSRWalkedFile(path: path, pathInWork: pathInWork, pathInSearch: pathInSearch))
        case .other:
          continue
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
