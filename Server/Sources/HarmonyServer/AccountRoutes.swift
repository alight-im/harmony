import HarmonyCore
import Hummingbird
import KwiftDB
import NIOCore

/// `GET /account`: the Harmony account the bearer token signs in as, as
/// plain text. An app signing in with an Alight Account asks it once, so it
/// opens the replica of the account the server linked it to — for someone
/// who used Harmony through Clerk, their Clerk-era account (docs/DATA.md,
/// Sign-in).
struct AccountRoutes: Sendable {
  let signIn: SignIn

  func add<Context: RequestContext>(to router: Router<Context>) {
    router.get("account") { request, _ in
      guard let header = request.headers[.authorization], header.hasPrefix("Bearer ") else {
        return Self.text(.unauthorized, "sign in required")
      }
      let identity: Value
      do { identity = try await signIn.authenticate(.text(String(header.dropFirst(7)))) } catch {
        // `authenticate` has logged why; the app shows the reason as is.
        return Self.text(.unauthorized, Self.reason(error))
      }
      guard case .text(let owner) = identity else { return Self.text(.unauthorized, "sign in required") }
      return Self.text(.ok, owner)
    }
  }

  /// A plain-text answer that is never cached.
  private static func text(_ status: HTTPResponse.Status, _ body: String) -> Response {
    var headers = HTTPFields()
    headers[.contentType] = "text/plain; charset=utf-8"
    headers[.cacheControl] = "no-store"
    return Response(status: status, headers: headers, body: ResponseBody(byteBuffer: ByteBuffer(string: body)))
  }

  /// The person-facing reason a sign-in was refused.
  private static func reason(_ error: any Error) -> String {
    guard case FunctionFailure.refused(let message) = error else { return "sign in required" }
    let prefix = "sign in required: "
    return message.hasPrefix(prefix) ? String(message.dropFirst(prefix.count)) : message
  }
}
