import Foundation
import HarmonyCore
import HarmonyWorker
import Hummingbird
import KwiftDB
import NIOCore
import NIOFoundationCompat

/// Serves immutable cold-archived conversation blobs for read-only viewing and
/// hydrates them back into KwiftDB on interactive writes.
///
/// Authenticated identically to ``FileRoutes`` with the caller's sync bearer token.
struct ColdBlobRoutes: Sendable {
  let signIn: SignIn
  let archiver: ConversationArchiver

  func add<Context: RequestContext>(to router: Router<Context>) {
    // Read-only cold snapshot fetch: immutable, cached forever by SHA-256,
    // never hydrates KwiftDB or resets the inactivity timer.
    router.get("cold/:conversation/:sha256") { request, context in
      let owner = try await owner(request)
      let conversation = try context.parameters.require("conversation")
      let sha256 = try context.parameters.require("sha256")
      let data: Data
      do {
        data = try await archiver.readColdBlob(owner: owner, conversation: conversation, sha256: sha256)
      } catch ColdBlobStoreError.notFound {
        throw HTTPError(.notFound)
      }
      var headers = HTTPFields()
      headers[.contentType] = "application/octet-stream"
      headers[.cacheControl] = "private, max-age=31536000, immutable"
      return Response(status: .ok, headers: headers, body: ResponseBody(byteBuffer: ByteBuffer(data: data)))
    }

    // Interactive write hydration: loads the immutable blob back into KwiftDB,
    // clears `coldBlob`, and resets the conversation's inactivity timer.
    router.post("cold/:conversation/hydrate") { request, context in
      let owner = try await owner(request)
      let conversation = try context.parameters.require("conversation")
      let now = Int64((Date().timeIntervalSince1970 * 1000).rounded())
      let hydrated: Bool
      do {
        hydrated = try await archiver.hydrate(owner: owner, conversation: conversation, now: now)
      } catch ColdBlobStoreError.notFound {
        throw HTTPError(.notFound)
      }
      return Response(
        status: .ok,
        body: ResponseBody(byteBuffer: ByteBuffer(string: hydrated ? "hydrated" : "hot"))
      )
    }
  }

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
}
