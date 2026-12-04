import Foundation

/// Asks the server which Harmony account an Alight Account signs in as
/// (`GET /account`, docs/DATA.md, Sign-in). The first time someone signs in
/// with an Alight Account, this is where the server links it to the account
/// they had through Clerk, by verified email.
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
      throw .unavailable("\(error.localizedDescription)")
    }
    let text = String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200 where !text.isEmpty:
      return text
    case 401 where text == "malformed" && token.hasPrefix("alt1."):
      // A server rolling between verifier versions can reject a valid app grant.
      throw .unavailable("Harmony sign-in is temporarily unavailable.")
    case 401:
      throw .refused(text.isEmpty ? "The server didn’t accept this Alight Account." : text)
    case let status:
      throw .unavailable("The server answered \(status.map(String.init) ?? "nothing").")
    }
  }
}

/// Why the server's account for an Alight Account is not known.
enum AccountOwnerLookupError: Error, Equatable {
  /// The server refused the sign-in, saying why.
  case refused(String)
  /// The server could not be reached; trying again may work.
  case unavailable(String)

  /// The server may send internal verifier diagnostics in a rejection.
  /// Never expose that response as interface copy.
  func message(for profile: DeviceAccountProfile) -> String {
    switch self {
    case .refused where profile.organization != nil:
      "Tap \(profile.displayName) to retry, or choose another account."
    case .refused:
      "Harmony couldn’t verify your sign-in. Sign in again or choose another account."
    case .unavailable:
      "Can’t connect right now. Retrying automatically."
    }
  }
}
