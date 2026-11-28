import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Finds Clerk users by email address, so an Alight Account can be linked to
/// the Harmony account its owner made while apps signed in with Clerk.
public protocol ClerkUserDirectory: Sendable {
  /// The ids of the Clerk users that have `email` as a verified address.
  func users(withVerifiedEmail email: String) async throws(ClerkUserDirectoryError) -> [String]
}

/// Why the Clerk user directory could not answer.
public enum ClerkUserDirectoryError: Error, Sendable, Equatable {
  /// Clerk could not be reached or answered something unexpected.
  case unavailable(String)
}

/// Clerk's Backend API (`GET /v1/users?email_address=`), with the instance's
/// secret key. Only addresses Clerk marks `verified` count.
///
/// The answer is JSON because Clerk's API is; nothing past this type sees
/// JSON.
public struct ClerkBackendUserDirectory: ClerkUserDirectory {
  private let secretKey: String
  private let base: URL
  private let session: URLSession

  /// The directory `secretKey` (`sk_test_…` or `sk_live_…`) opens at `base`
  /// (by default Clerk's Backend API); nil for any other text.
  public init?(secretKey: String, base: URL? = nil, session: URLSession = .shared) {
    guard secretKey.hasPrefix("sk_test_") || secretKey.hasPrefix("sk_live_"), secretKey.count > 16,
      let base = base ?? URL(string: "https://api.clerk.com/v1/")
    else { return nil }
    self.secretKey = secretKey
    self.base = base
    self.session = session
  }

  public func users(withVerifiedEmail email: String) async throws(ClerkUserDirectoryError) -> [String] {
    guard var components = URLComponents(url: base.appending(path: "users"), resolvingAgainstBaseURL: false) else {
      throw .unavailable("bad Clerk API base \(base)")
    }
    components.queryItems = [URLQueryItem(name: "email_address", value: email), URLQueryItem(name: "limit", value: "10")]
    guard let url = components.url else { throw .unavailable("bad Clerk users URL") }
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    request.setValue("Bearer \(secretKey)", forHTTPHeaderField: "Authorization")
    let body: Data
    let response: URLResponse
    do {
      (body, response) = try await session.data(for: request)
    } catch {
      throw .unavailable("Clerk users request failed: \(error)")
    }
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200 else { throw .unavailable("Clerk users answered HTTP \(status)") }
    let users: [User]
    do {
      users = try JSONDecoder().decode([User].self, from: body)
    } catch {
      throw .unavailable("Clerk users answer could not be read: \(error)")
    }
    let wanted = email.lowercased()
    return users.filter { user in
      user.emailAddresses.contains { $0.emailAddress.lowercased() == wanted && $0.verification?.status == "verified" }
    }.map(\.id)
  }

  private struct User: Decodable {
    let id: String
    let emailAddresses: [EmailAddress]
    enum CodingKeys: String, CodingKey {
      case id
      case emailAddresses = "email_addresses"
    }
  }

  private struct EmailAddress: Decodable {
    let emailAddress: String
    let verification: Verification?
    enum CodingKeys: String, CodingKey {
      case emailAddress = "email_address"
      case verification
    }
  }

  private struct Verification: Decodable {
    let status: String?
  }
}
