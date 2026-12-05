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
  #if !os(WASI)
    /// How long a search may take; tests shorten it.
    var searchTime = HSRSearchTime.standard
  #endif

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
    if machine != nil || HSRCallRecorder.isRecording { return try Self.remote("files.read", HSRFileRequest(path: path), on: machine) }
    let file = try url(path)
    guard FileManager.default.fileExists(atPath: file.path) else { throw HSRFileError.missing(path) }
    return try String(contentsOf: file, encoding: .utf8)
  }

  /// Writes UTF-8 text, creating parent folders, relative to the selected folder.
  public func write(_ text: String, to path: String, on machine: String? = nil) throws {
    if machine != nil || HSRCallRecorder.isRecording {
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
    if machine != nil || HSRCallRecorder.isRecording { return try Self.remote("files.list", HSRFileRequest(path: path), on: machine) }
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
    if machine != nil || HSRCallRecorder.isRecording {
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
  /// directory traversal, decoding or matching. Options are modifiers, in
  /// any order, and `run()` performs it:
  ///
  ///     let found = try HSR.files.search("CargoHSR").in("apps").glob("*.swift").limit(12).run()
  ///     let files = try HSR.files.search("TODO").filesOnly().run().total
  ///
  /// See ``HSRFileSearch`` for every option. Paths in results are relative to
  /// the Work folder.
  public func search(_ pattern: String) -> HSRFileSearch {
    HSRFileSearch(files: self, pattern: pattern)
  }

  /// Runs a search ``HSRFileSearch/run()`` built.
  func runSearch(_ request: HSRFileSearchRequest, on machine: String?) throws -> HSRSearchResult {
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
  /// and `**` are supported. Symlinks resolving outside Work are skipped, and
  /// so are folders below `in` that cannot be opened, which a search names in
  /// ``HSRSearchResult/unsearched``.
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

  /// One file operation run by a host: on another machine, in the
  /// conversation's Work folder there (PLUGIN_ARCHITECTURE.md, Calls on
  /// another machine), or here when a button's call is written down.
  private static func remote<Request: Encodable, Response: Decodable>(
    _ operation: String, _ request: Request, on machine: String? = nil
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "HSR", operation: operation, request: request, on: machine, as: Response.self)
  }

  /// Runs a file operation another machine forwarded here, against this
  /// file system; answers its result's HSR wire bytes (``HSRWire``).
  func serve(_ operation: String, _ payload: Data) throws -> Data {
    try checkCancelled()
    let request = try HSRWire.decode(HSRFileRequest.self, from: payload)
    switch operation {
    case "files.read": return try HSRWire.encode(try read(request.path))
    case "files.write":
      try write(request.text ?? "", to: request.path)
      return try HSRWire.encode(true)
    case "files.list": return try HSRWire.encode(try list(request.path))
    case "files.delete":
      try delete(request.path)
      return try HSRWire.encode(true)
    case "files.search":
      #if os(WASI)
        throw HSRFileError.unsupported(operation)
      #else
        let search = try HSRWire.decode(HSRFileSearchRequest.self, from: payload)
        return try HSRWire.encode(try performSearch(search))
      #endif
    case "files.find":
      #if os(WASI)
        throw HSRFileError.unsupported(operation)
      #else
        let search = try HSRWire.decode(HSRFileFindRequest.self, from: payload)
        return try HSRWire.encode(try performFind(search))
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
      var unsearched = HSRUnsearched()
      let started = ContinuousClock.now
      let files = try filesToSearch(
        at: searchRoot, globs: request.glob, until: started + searchTime.listing, unsearched: &unsearched)
      let deadline = started + searchTime.whole
      var matches: [HSRMatch] = []
      var total = 0
      var encodedSize = 256
      var canStoreMore = true

      let searched = globs.isEmpty ? files : files.filter { file in globs.contains { $0.matches(file.pathInSearch) } }
      for (index, file) in searched.enumerated() {
        try checkCancelled()
        guard ContinuousClock.now < deadline else {
          unsearched.addNotReached(files: searched.count - index)
          break
        }
        // The system reads the files after this one while it is searched.
        if index == 0 {
          for next in searched.prefix(Self.readAheadFiles) { HSRSearchFileReader.readAhead(atPath: next.path) }
        } else if index + Self.readAheadFiles - 1 < searched.count {
          HSRSearchFileReader.readAhead(atPath: searched[index + Self.readAheadFiles - 1].path)
        }
        guard let data = searchableBytes(of: file, unsearched: &unsearched),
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
          let matchSize = try HSRWire.encode(match).count
          if encodedSize + matchSize + 2 <= Self.maximumSearchResultBytes {
            matches.append(match)
            encodedSize += matchSize + 1
          } else {
            canStoreMore = false
          }
        }
      }
      return HSRSearchResult(matches: matches, total: total, truncated: total > matches.count, unsearched: unsearched)
    }

    /// The bytes of `file`, or nil when it is binary or is added to
    /// `unsearched`: one file that cannot be read does not end the search.
    private func searchableBytes(of file: HSRWalkedFile, unsearched: inout HSRUnsearched) -> Data? {
      do {
        switch try HSRSearchFileReader.content(atPath: file.path) {
        case .bytes(let data): return data
        case .binary: return nil
        case .notOnDisk:
          unsearched.addNotOnDisk()
          return nil
        }
      } catch {
        unsearched.addUnreadable(file.pathInWork, reason: Self.reason(for: error))
        return nil
      }
    }

    private static func reason(for error: any Error) -> String {
      (error as? HSRFileAccessError)?.reason ?? error.localizedDescription
    }

    private func performFind(_ request: HSRFileFindRequest) throws -> [String] {
      let glob = try HSRFileGlob(request.glob)
      let searchRoot = try url(request.path, allowRoot: true)
      guard FileManager.default.fileExists(atPath: searchRoot.path(percentEncoded: false)) else {
        throw HSRFileError.missing(request.path)
      }
      let target = try resolved(searchRoot)
      guard try Self.isDirectory(target) else { throw HSRFileError.notDirectory(request.path) }
      var unsearched = HSRUnsearched()
      // No time limit: `find` returns names alone and could not say that some are missing.
      return try filesToSearch(at: searchRoot, globs: [request.glob], until: nil, unsearched: &unsearched)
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
    /// `searchRoot` names. Folders below it that cannot be opened, and those
    /// not opened by `deadline`, are added to `unsearched`. Folders are opened
    /// level by level, so one huge folder does not use up the time of those
    /// beside it.
    private func filesToSearch(
      at searchRoot: URL, globs: [String], until deadline: ContinuousClock.Instant?, unsearched: inout HSRUnsearched
    ) throws -> [HSRWalkedFile] {
      let target = try resolved(searchRoot)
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
        visited.insert(folder.resolvedPath)
        // The folder the search was given has to open; one below it does not.
        let skipping = Self.skipped(for: globs)
        var level = try collectFiles(
          try HSRDirectoryEntry.entries(inDirectory: folder.path), of: folder, skipping: skipping, files: &files)
        while !level.isEmpty {
          var next: [HSRWalkFolder] = []
          for (index, folder) in level.enumerated() {
            try checkCancelled()
            if let deadline, ContinuousClock.now >= deadline {
              for missed in level[index...] + next { unsearched.addNotListed(missed.pathInWork) }
              return files.sorted { $0.pathInWork < $1.pathInWork }
            }
            guard visited.insert(folder.resolvedPath).inserted else { continue }
            let entries: [HSRDirectoryEntry]
            do {
              entries = try HSRDirectoryEntry.entries(inDirectory: folder.path)
            } catch {
              unsearched.addUnreadable(folder.pathInWork, reason: Self.reason(for: error))
              continue
            }
            next += try collectFiles(entries, of: folder, skipping: skipping, files: &files)
          }
          level = next
        }
        return files.sorted { $0.pathInWork < $1.pathInWork }
      }
      guard try Self.isRegularFile(target) else {
        throw HSRFileError.notFile(searchRoot.path(percentEncoded: false))
      }
      return [HSRWalkedFile(
        path: searchRoot.path(percentEncoded: false), pathInWork: pathInsideWork(searchRoot),
        pathInSearch: relativePath(searchRoot, to: searchRoot))]
    }

    /// Adds the regular files among `entries` of `folder` to `files` and
    /// returns the folders among them. Each folder is listed once with its
    /// entries' kinds (``HSRDirectoryEntry``), so only a symlink costs a
    /// lookup of its own: it is resolved, and skipped when it leads outside
    /// the Work folder. Entries are visited in case-insensitive name order, so
    /// which of two paths to one directory is walked never depends on the
    /// file system's listing order.
    private func collectFiles(
      _ entries: [HSRDirectoryEntry], of folder: HSRWalkFolder, skipping: Set<String>, files: inout [HSRWalkedFile]
    ) throws -> [HSRWalkFolder] {
      var folders: [HSRWalkFolder] = []
      let keyed: [(entry: HSRDirectoryEntry, key: String)] = entries.map { ($0, $0.name.lowercased()) }
      let ordered = keyed.sorted { left, right in
        left.key == right.key ? left.entry.name < right.entry.name : left.key < right.key
      }.map(\.entry)
      for entry in ordered {
        let name = entry.name
        // Plain-name check first: the skipped folders are never looked into.
        if skipping.contains(name) || (name.hasPrefix(".build-") && skipping.contains(".build")) { continue }
        let path = folder.path(of: name)
        let pathInWork = folder.pathInWork + name
        let pathInSearch = folder.pathInSearch + name
        switch entry.kind {
        case .symbolicLink:
          guard FileManager.default.fileExists(atPath: path) else { continue }
          let childTarget = try resolved(URL(filePath: path))
          // A Work symlink may point outside its capability root.
          guard isWithin(childTarget) else { continue }
          if try Self.isDirectory(childTarget) {
            folders.append(HSRWalkFolder(
              path: path, resolvedPath: normalizedPath(childTarget),
              pathInWork: pathInWork + "/", pathInSearch: pathInSearch + "/"))
          } else if try Self.isRegularFile(childTarget) {
            files.append(HSRWalkedFile(path: path, pathInWork: pathInWork, pathInSearch: pathInSearch))
          }
        case .directory:
          folders.append(HSRWalkFolder(
            path: path, resolvedPath: folder.resolvedPath(of: name),
            pathInWork: pathInWork + "/", pathInSearch: pathInSearch + "/"))
        case .regularFile:
          files.append(HSRWalkedFile(path: path, pathInWork: pathInWork, pathInSearch: pathInSearch))
        case .other:
          continue
        }
      }
      return folders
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
    guard isWithin(file), try isWithin(resolved(file)) else { throw HSRFileError.outsideFolder(path) }
    return file
  }

  func revalidate(_ file: URL) throws {
    let candidate = file.standardizedFileURL
    guard isWithin(candidate), try isWithin(resolved(candidate)) else {
      throw HSRFileError.outsideFolder(file.lastPathComponent)
    }
  }

  private func resolved(_ file: URL) throws -> URL {
    var current = file
    var suffix: [String] = []
    while normalizedPath(current) != normalizedPath(root) {
      try checkCancelled()
      let parent = current.deletingLastPathComponent()
      guard isWithin(parent), normalizedPath(parent) != normalizedPath(current) else {
        throw HSRFileError.outsideFolder(file.lastPathComponent)
      }
      // A dangling symbolic link looks missing to fileExists. Never create its target.
      do {
        let path = normalizedPath(current)
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink,
           !FileManager.default.fileExists(atPath: path) {
          throw HSRFileError.outsideFolder(file.lastPathComponent)
        }
        break
      } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
        suffix.append(current.lastPathComponent)
        current = parent
      }
    }
    var result = current.resolvingSymlinksInPath()
    for component in suffix.reversed() { result.append(path: component) }
    return result.standardizedFileURL
  }

  private func isWithin(_ candidate: URL) -> Bool {
    let rootPath = normalizedPath(root)
    let candidatePath = normalizedPath(candidate)
    return candidatePath == rootPath || candidatePath.hasPrefix(rootPath == "/" ? "/" : rootPath + "/")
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
  /// Exact matching-line count in what was searched, or matching-file count
  /// when `filesOnly` is true.
  public let total: Int
  /// Whether one or more matches were omitted from `matches`.
  public let truncated: Bool
  /// What could not be searched. Unless it is empty, no matches does not
  /// mean the text is nowhere.
  public let unsearched: HSRUnsearched

  public init(matches: [HSRMatch], total: Int, truncated: Bool, unsearched: HSRUnsearched = HSRUnsearched()) {
    self.matches = matches
    self.total = total
    self.truncated = truncated
    self.unsearched = unsearched
  }

  public var description: String {
    let summary = "\(matches.count) of \(total) matches" + (truncated ? " (truncated)" : "")
    let gaps = unsearched.isEmpty ? [] : [unsearched.description]
    return ([summary] + gaps + matches.map(\.description)).joined(separator: "\n")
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
