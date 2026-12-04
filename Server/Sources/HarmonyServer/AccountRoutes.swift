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
        // A temporary key or account-store outage must not prompt a new login.
        // Keep verifier and storage diagnostics in the server logs.
        if (error as? FunctionFailure) == SignIn.unavailable {
          return Self.text(.serviceUnavailable, "Sign-in is temporarily unavailable. Try again shortly.")
        }
        return Self.text(.unauthorized, "Harmony couldn’t verify your sign-in. Please sign in again.")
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
}
