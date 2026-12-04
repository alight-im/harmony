import Foundation

/// Asks the server which Harmony account an Alight Account signs in as
/// (`GET /account`, docs/DATA.md, Sign-in): the account the server linked
/// that Alight Account to, or a new one at the person's first sign-in.
enum AccountOwnerLookup {
  /// The Harmony account `token` signs in as on the server at `base`.
  static func owner(base: URL, token: String, session: URLSession = .shared) async throws(AccountOwnerLookupError) -> String {
    var request = URLRequest(url: base.appending(path: "account"), cachePolicy: .reloadIgnoringLocalCacheData)
    request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
    request.timeoutInterval = 30
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let body: Data
    let response: URLResponse
    do {
      (body, response) = try await session.data(for: request)
    } catch {
      throw .unreachable(error.localizedDescription)
    }
    let text = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200 where !text.isEmpty:
      return text
    case 401 where text == "malformed" && token.hasPrefix("alt1."):
      // A server rolling between verifier versions can reject a valid app grant.
      throw .verifierUpdating
    case 401:
      throw .refused(text.isEmpty ? "The server didn’t accept this Alight Account." : text)
    case let status:
      throw .serverAnswered(status: status)
    }
  }
}

/// Why the server's account for an Alight Account is not known.
enum AccountOwnerLookupError: LocalizedError, Equatable {
  /// The server refused the sign-in, saying why.
  case refused(String)
  /// The server could not be reached; trying again may work.
  case unreachable(String)
  /// The server is between verifier versions and rejected a valid app grant.
  case verifierUpdating
  /// The server answered something that says neither yes nor no.
  case serverAnswered(status: Int?)

  var errorDescription: String? {
    switch self {
    case .refused: "Sign in again to verify this account."
    case .unreachable(let reason): "Harmony couldn’t reach the server: \(reason)"
    case .verifierUpdating: "Harmony sign-in is being updated. Try again in a minute."
    case .serverAnswered(let status?): "Harmony’s server answered with status \(status). Try again in a minute."
    case .serverAnswered(nil): "Harmony’s server gave no answer that could be read. Try again in a minute."
    }
  }
}
