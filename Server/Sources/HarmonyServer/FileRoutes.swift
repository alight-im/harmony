import Foundation
import Logging
import HarmonyCore
import HarmonyWorker
import Hummingbird
import KwiftDB
import NIOCore
import NIOFoundationCompat

/// Moves a file's bytes between apps and the file store over HTTP
/// (docs/DATA.md, Moving bytes). The token signs in the same way as a sync
/// `hello`, and every key is under the caller's own `files/<owner>/`.
struct FileRoutes: Sendable {
  private static let logger = Logger(label: "harmony.files")
  let signIn: SignIn
  let store: any FileStore
  /// The Apps' packages, from harmonyd's cache by hash.
  let packages: AppPackages

  /// The largest file an app may store, V1's limit.
  static let maximumSize = 50 * 1024 * 1024

  func add<Context: RequestContext>(to router: Router<Context>) {
    router.put("files/:file") { request, context in
      let key = try await key(request, context)
      if let length = request.headers[.contentLength].flatMap(Int.init), length > Self.maximumSize {
        throw HTTPError(.contentTooLarge)
      }
      let chunks = FileUploadChunks(base: request.body, limit: Self.maximumSize)
      do {
        _ = try await store.put(chunks, forKey: key)
      } catch is FileUploadChunks<RequestBody>.TooLarge {
        throw HTTPError(.contentTooLarge)
      } catch let error as FileStoreError {
        throw storageFailure(error, operation: "upload")
      }
      return Response(status: .created, body: ResponseBody(byteBuffer: ByteBuffer(string: key.text)))
    }
    router.get("files/:file") { request, context in
      try await download(try await key(request, context))
    }
    // An App's package by its hash, or its icon (PLUGIN_ARCHITECTURE.md,
    // Every device holds only its installed Apps). Both names say exactly
    // which bytes they are, so both are cacheable as immutable.
    router.get("apps/:app/:file") { request, context in
      let owner = try await owner(request)
      let app = try context.parameters.require("app")
      let file = try context.parameters.require("file")
      if let sha256 = AppPackageHash.of(packageFileName: file) {
        return try await package(owner: owner, app: app, sha256: sha256, request: request)
      }
      guard file.hasSuffix(".png") else { throw HTTPError(.notFound) }
      let key: FileKey
      do { key = try FileKey("apps/\(app)/\(file)") } catch {
        throw HTTPError(.badRequest, message: "\(error)")
      }
      return try await download(key)
    }
  }

  /// Streams `owner`'s package of `app` with the hash `sha256` from
  /// harmonyd's cache; 304 when the device already has it.
  private func package(owner: String, app: String, sha256: String, request: Request) async throws -> Response {
    var headers = HTTPFields()
    headers[.cacheControl] = "private, max-age=31536000, immutable"
    headers[.eTag] = "\"\(sha256)\""
    if request.headers[.ifNoneMatch] == headers[.eTag] { return Response(status: .notModified, headers: headers) }
    let package: AppPackageCache.Package
    do {
      package = try await packages.package(owner: owner, app: app, sha256: sha256)
    } catch let error as AppPackageCacheError {
      switch error {
      case .notStored, .otherBytes: throw HTTPError(.notFound, message: "\(error)")
      case .storage:
        Self.logger.error("Harmony storage unavailable", metadata: ["operation": "app", "error": "\(error)"])
        throw HTTPError(.serviceUnavailable, message: "Harmony storage is temporarily unavailable.")
      }
    }
    headers[.contentType] = "application/octet-stream"
    let handle = package.handle
    return Response(
      status: .ok,
      headers: headers,
      body: ResponseBody(contentLength: Int(package.size)) { writer in
        defer {
          do { try handle.close() } catch {
            Self.logger.warning("app package not closed", metadata: ["error": "\(error)"])
          }
        }
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
          try await writer.write(ByteBuffer(data: chunk))
        }
        try await writer.finish(nil)
      }
    )
  }

  /// The HTTP answer for a file store failure.
  private func storageFailure(_ error: FileStoreError, operation: String) -> HTTPError {
    switch error {
    case .notFound: return HTTPError(.notFound)
    case .backend(let reason):
      // The backend message can contain a private object key. Only record
      // the operation and class of failure, never a path or bearer token.
      let denied = reason.hasSuffix("HTTP 401") || reason.hasSuffix("HTTP 403")
      Self.logger.error("Harmony storage unavailable",
        metadata: ["operation": "\(operation)", "accessDenied": "\(denied)"])
      return HTTPError(.serviceUnavailable, message: "Harmony storage is temporarily unavailable.")
    }
  }

  /// The bytes stored at `key`, or 404. A key never names other bytes: an
  /// attachment's id is new for each file, and an App's icon is named by
  /// its package's hash.
  private func download(_ key: FileKey) async throws -> Response {
    do { return try await readFile(key) }
    catch let error as FileStoreError { throw storageFailure(error, operation: "download") }
  }

  private func readFile(_ key: FileKey) async throws -> Response {
    guard let metadata = try await store.metadata(of: key) else { throw HTTPError(.notFound) }
    let chunks = try await store.get(key)
    var headers = HTTPFields()
    headers[.contentType] = "application/octet-stream"
    headers[.cacheControl] = "private, max-age=31536000, immutable"
    return Response(
      status: .ok,
      headers: headers,
      body: ResponseBody(contentLength: Int(metadata.size)) { writer in
        for try await chunk in chunks { try await writer.write(ByteBuffer(data: chunk)) }
        try await writer.finish(nil)
      }
    )
  }

  /// The account the request's token signs in as; 401 without a valid one.
  private func owner(_ request: Request) async throws -> String {
    guard let header = request.headers[.authorization], header.hasPrefix("Bearer ") else {
      throw HTTPError(.unauthorized)
    }
    let identity: Value
    do { identity = try await signIn.authenticate(.text(String(header.dropFirst(7)))) } catch {
      throw HTTPError(.unauthorized, message: "\(error)")
    }
    guard case .text(let owner) = identity else { throw HTTPError(.unauthorized) }
    return owner
  }

  /// The caller's key for the `file` in the path; 401 without a valid token,
  /// 400 for a file id a key cannot hold.
  private func key<Context: RequestContext>(_ request: Request, _ context: Context) async throws -> FileKey {
    let owner = try await owner(request)
    do {
      return try FileKey.file(owner: owner, file: context.parameters.require("file"))
    } catch {
      throw HTTPError(.badRequest, message: "\(error)")
    }
  }
}
