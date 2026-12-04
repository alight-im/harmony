import Foundation
import Logging
import HarmonyCore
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
    // The operator's published Apps, the same for every signed-in account
    // (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps).
    router.get("apps/:app/:file") { request, context in
      _ = try await owner(request)
      let key: FileKey
      do {
        key = try FileKey("apps/\(try context.parameters.require("app"))/\(try context.parameters.require("file"))")
      } catch {
        throw HTTPError(.badRequest, message: "\(error)")
      }
      return try await download(key, patchable: true)
    }
  }

  /// The bytes stored at `key`, or 404. An attachment's key never names
  /// other bytes; an App version's file can be replaced by a patch of the
  /// same version, so it is checked again on every download.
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

  private func download(_ key: FileKey, patchable: Bool = false) async throws -> Response {
    do { return try await readFile(key, patchable: patchable) }
    catch let error as FileStoreError { throw storageFailure(error, operation: patchable ? "app" : "download") }
  }

  private func readFile(_ key: FileKey, patchable: Bool) async throws -> Response {
    guard let metadata = try await store.metadata(of: key) else { throw HTTPError(.notFound) }
    let chunks = try await store.get(key)
    var headers = HTTPFields()
    headers[.contentType] = "application/octet-stream"
    headers[.cacheControl] = patchable ? "private, no-cache" : "private, max-age=31536000, immutable"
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
