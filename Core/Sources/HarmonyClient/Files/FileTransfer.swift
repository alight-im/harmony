import Foundation
import HarmonyCore
import Logging

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Moves attachment bytes to and from the server's file routes
/// (docs/DATA.md, Moving bytes), signing in with the same token as sync.
///
/// Downloads are kept in memory for the session and on disk in the caches
/// directory, since a file id never names other bytes.
public actor FileTransfer {
  public typealias Credentials = @Sendable () async throws -> String

  private let base: URL
  private let credentials: Credentials
  private let session: URLSession
  private let directory: URL
  private var memory: [String: Data] = [:]
  private var memoryBytes = 0
  private var previewReceipts: [String: String] = [:]

  /// The most bytes kept in memory; older entries go first past it.
  private static let memoryLimit = 12 * 1024 * 1024

  /// - Parameters:
  ///   - base: The server's HTTP root, such as `https://harmony.alight.im`.
  ///   - credentials: A fresh sign-in token for each request.
  ///   - directory: Where downloads are cached on disk.
  public init(base: URL, credentials: @escaping Credentials, directory: URL, session: URLSession = .shared) {
    self.base = base
    self.credentials = credentials
    self.directory = directory
    self.session = session
  }

  /// The HTTP root that moves bytes for the server whose sync host is `host`
  /// (docs/DATA.md, Moving bytes): a `sync.<domain>` host is served over HTTPS
  /// at `https://<domain>`; any other server answers on its HTTP port.
  public static func base(forSyncHost host: String) -> URL {
    let normalized = host.trimmingCharacters(in: .whitespaces).lowercased()
    if normalized == "harmony.alight.im", let url = URL(string: "https://harmony.alight.im") { return url }
    if normalized.hasPrefix("sync.") {
      let webHost = String(normalized.dropFirst("sync.".count))
      if !webHost.isEmpty, let url = URL(string: "https://\(webHost)") {
        return url
      }
    }
    var components = URLComponents()
    components.scheme = "http"
    components.host = normalized.isEmpty ? host : normalized
    components.port = 3000
    return components.url ?? URL(string: "http://localhost:3000")!
  }

  /// Stores `data` as `file` and answers its file store key, the attachment's
  /// `location`.
  public func upload(_ data: Data, file: String) async throws -> String {
    var request = try await request(for: file)
    request.httpMethod = "PUT"
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    let (body, response) = try await session.upload(for: request, from: data)
    try Self.check(response, expecting: 201)
    if let tag = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "ETag"),
       tag.wholeMatch(of: /"harmony-preview-[0-9A-F-]{36}"/) != nil {
      previewReceipts[file] = tag
      return String(decoding: body, as: UTF8.self)
    }
    remember(data, for: file)
    keepOnDisk(data, for: file)
    return String(decoding: body, as: UTF8.self)
  }

  /// Discards an upload removed from a draft. Only a preview server can
  /// issue the matching receipt. A send or avatar assignment takes precedence.
  public func discardDraftUpload(_ file: String) async throws {
    guard let receipt = previewReceipts[file] else { return }
    var request = try await request(for: file)
    request.httpMethod = "DELETE"
    request.setValue(receipt, forHTTPHeaderField: "If-Match")
    let (_, response) = try await session.data(for: request)
    if (response as? HTTPURLResponse)?.statusCode != 409 {
      try Self.check(response, expecting: 204)
    }
    guard previewReceipts[file] == receipt else { return }
    previewReceipts[file] = nil
    memoryBytes -= memory.removeValue(forKey: file)?.count ?? 0
  }

  /// The bytes of `file`, from memory, the disk cache or the server.
  public func data(for file: String) async throws -> Data {
    if let data = memory[file] { return data }
    let cached = cacheURL(for: file)
    if FileManager.default.fileExists(atPath: cached.path(percentEncoded: false)) {
      let data = try Data(contentsOf: cached, options: .mappedIfSafe)
      remember(data, for: file)
      return data
    }
    let (data, response) = try await session.data(for: try await request(for: file))
    try Self.check(response, expecting: 200)
    if (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Cache-Control")?.contains("no-store") == true {
      return data
    }
    remember(data, for: file)
    keepOnDisk(data, for: file)
    return data
  }

  /// The `.hsr` package of the App `app` whose bytes hash to `sha256`
  /// (`GET /apps/<app>/<sha256>.hsr`, PLUGIN_ARCHITECTURE.md, Every device
  /// holds only its installed Apps). A hash always names the same bytes.
  /// Not cached here: the caller keeps it in the plugins folder.
  public func appPackage(app: String, sha256: String) async throws -> Data {
    let valid = { (value: String) in !value.isEmpty && !value.contains("/") && value != "." && value != ".." }
    guard valid(app), AppPackageHash.isValid(sha256) else { throw FileTransferError.invalidFile("\(app)/\(sha256)") }
    var request = URLRequest(url: base.appending(path: "apps").appending(path: app).appending(path: "\(sha256).hsr"))
    request.setValue("Bearer \(try await credentials())", forHTTPHeaderField: "Authorization")
    let (data, response) = try await session.data(for: request)
    try Self.check(response, expecting: 200)
    return data
  }

  /// An App's icon, from the server's published Apps (`apps/<app>/<version>.png`,
  /// the `icon` of its ``AppDetails``); kept in memory and on disk like an
  /// attachment, since a version's icon key names the same picture.
  public func appIcon(_ key: String) async throws -> Data {
    let parts = key.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "apps", parts[2].hasSuffix(".png"),
      parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
    else { throw FileTransferError.invalidFile(key) }
    let name = parts.joined(separator: "-")
    if let data = memory[name] { return data }
    let cached = cacheURL(for: name)
    if FileManager.default.fileExists(atPath: cached.path(percentEncoded: false)) {
      let data = try Data(contentsOf: cached, options: .mappedIfSafe)
      remember(data, for: name)
      return data
    }
    var request = URLRequest(url: parts.reduce(base) { $0.appending(path: String($1)) })
    request.setValue("Bearer \(try await credentials())", forHTTPHeaderField: "Authorization")
    let (data, response) = try await session.data(for: request)
    try Self.check(response, expecting: 200)
    remember(data, for: name)
    keepOnDisk(data, for: name)
    return data
  }

  /// Reads an archived conversation's immutable cold snapshot from memory,
  /// disk cache, or the server (`GET /cold/<conversation>/<sha256>`),
  /// verifying its SHA-256 checksum. Does not hydrate KwiftDB or reset the
  /// conversation's inactivity timer.
  public func coldSnapshot(conversation: String, ref: ColdBlobRef) async throws -> ConversationColdSnapshot {
    let valid = { (value: String) in !value.isEmpty && !value.contains("/") && value != "." && value != ".." }
    guard valid(conversation), valid(ref.sha256) else {
      throw FileTransferError.invalidFile("cold/\(conversation)/\(ref.sha256)")
    }
    let cacheName = "cold-\(ref.sha256.lowercased())"
    if let data = memory[cacheName] {
      return try ConversationColdSnapshot.decode(
        data, expectedSHA256: ref.sha256, expectedConversation: conversation
      )
    }
    let cached = cacheURL(for: cacheName)
    if FileManager.default.fileExists(atPath: cached.path(percentEncoded: false)) {
      let data = try Data(contentsOf: cached, options: .mappedIfSafe)
      let snapshot = try ConversationColdSnapshot.decode(
        data, expectedSHA256: ref.sha256, expectedConversation: conversation
      )
      remember(data, for: cacheName)
      return snapshot
    }
    var request = URLRequest(
      url: base.appending(path: "cold").appending(path: conversation).appending(path: ref.sha256.lowercased())
    )
    request.setValue("Bearer \(try await credentials())", forHTTPHeaderField: "Authorization")
    let (data, response) = try await session.data(for: request)
    try Self.check(response, expecting: 200)
    let snapshot = try ConversationColdSnapshot.decode(
      data, expectedSHA256: ref.sha256, expectedConversation: conversation
    )
    remember(data, for: cacheName)
    keepOnDisk(data, for: cacheName)
    return snapshot
  }

  /// Hydrates an archived conversation back into KwiftDB on the server
  /// (`POST /cold/<conversation>/hydrate`), restoring its `MessageRecord` rows
  /// and resetting its inactivity timer so interactive writes can proceed.
  public func hydrateConversation(_ conversation: String) async throws {
    guard !conversation.isEmpty, !conversation.contains("/"), conversation != ".", conversation != ".." else {
      throw FileTransferError.invalidFile("cold/\(conversation)/hydrate")
    }
    var request = URLRequest(
      url: base.appending(path: "cold").appending(path: conversation).appending(path: "hydrate")
    )
    request.httpMethod = "POST"
    request.setValue("Bearer \(try await credentials())", forHTTPHeaderField: "Authorization")
    let (_, response) = try await session.data(for: request)
    try Self.check(response, expecting: 200)
  }

  /// The smaller copy of the picture `file` kept for `maxPixels`, or nil
  /// when none is kept yet.
  public func smallerCopy(of file: String, maxPixels: Int) throws -> Data? {
    let cached = cacheURL(for: try Self.copyName(of: file, maxPixels: maxPixels))
    guard FileManager.default.fileExists(atPath: cached.path(percentEncoded: false)) else { return nil }
    return try Data(contentsOf: cached, options: .mappedIfSafe)
  }

  /// Keeps `data` in the disk cache as the smaller copy of the picture `file`
  /// for `maxPixels`, so showing it again needs neither the whole file nor a
  /// decode at full size. A file id never names other bytes, so a copy never
  /// goes stale.
  public func keepSmallerCopy(_ data: Data, of file: String, maxPixels: Int) throws {
    keepOnDisk(data, for: try Self.copyName(of: file, maxPixels: maxPixels))
  }

  private static func copyName(of file: String, maxPixels: Int) throws -> String {
    guard !file.isEmpty, !file.contains("/"), file != ".", file != ".." else { throw FileTransferError.invalidFile(file) }
    return "\(file)@\(maxPixels)"
  }

  /// Writes `data` to the disk cache. The bytes are already stored on the
  /// server and in memory, so a failed write costs only a later download:
  /// it is logged with its error rather than failing the transfer.
  private func keepOnDisk(_ data: Data, for file: String) {
    do { try write(data, for: file) } catch {
      Self.logger.warning("could not cache file", metadata: ["file": "\(file)", "error": "\(error)"])
    }
  }

  private static let logger = Logger(label: "harmony.files")

  /// Already loaded bytes of `file`, without waiting on the disk or network.
  public func cached(_ file: String) -> Data? { memory[file] }

  private func request(for file: String) async throws -> URLRequest {
    guard !file.isEmpty, !file.contains("/") else { throw FileTransferError.invalidFile(file) }
    var request = URLRequest(url: base.appending(path: "files").appending(path: file))
    request.setValue("Bearer \(try await credentials())", forHTTPHeaderField: "Authorization")
    return request
  }

  private static func check(_ response: URLResponse, expecting status: Int) throws {
    guard let http = response as? HTTPURLResponse else { throw FileTransferError.status(0) }
    guard http.statusCode == status else { throw FileTransferError.status(http.statusCode) }
  }

  /// Releases downloaded bytes without changing the account's disk cache.
  public func releaseMemory() {
    memory.removeAll()
    memoryBytes = 0
  }

  private func remember(_ data: Data, for file: String) {
    guard data.count <= Self.memoryLimit else { return }
    if let old = memory.updateValue(data, forKey: file) { memoryBytes -= old.count }
    memoryBytes += data.count
    while memoryBytes > Self.memoryLimit, let victim = memory.keys.first(where: { $0 != file }) {
      memoryBytes -= memory.removeValue(forKey: victim)?.count ?? 0
    }
  }

  private func cacheURL(for file: String) -> URL {
    directory.appending(path: file, directoryHint: .notDirectory)
  }

  private func write(_ data: Data, for file: String) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: cacheURL(for: file), options: .atomic)
  }
}
