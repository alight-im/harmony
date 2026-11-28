import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Where the sign-in learns an Alight Account's email address and whether
/// the pool has verified it.
public protocol AlightAccountEmailSource: Sendable {
  /// The email address of the person `accessToken` belongs to, and whether
  /// it is verified.
  func email(accessToken: String) async throws(AlightAccountEmailError) -> AlightAccountEmail
}

/// An Alight Account's email address as the user pool holds it.
public struct AlightAccountEmail: Sendable, Equatable {
  public var address: String
  public var verified: Bool

  public init(address: String, verified: Bool) {
    self.address = address
    self.verified = verified
  }
}

/// Why an Alight Account's email address could not be read.
public enum AlightAccountEmailError: Error, Sendable, Equatable {
  /// The pool refused the token: revoked, signed out or expired.
  case refused(String)
  /// The person has no email address.
  case missing
  /// The pool could not be reached or answered something unexpected.
  case unavailable(String)
}

/// Cognito's `GetUser`, called with the person's own access token, so the
/// answer is what the pool holds now — a revoked token is refused here too.
///
/// The request and answer are JSON because Cognito's API is; nothing past
/// this type sees JSON.
public struct CognitoGetUserEndpoint: AlightAccountEmailSource {
  private let url: URL
  private let session: URLSession

  public init(pool: AlightAccountPool, session: URLSession = .shared) {
    self.url = pool.userAPI
    self.session = session
  }

  public func email(accessToken: String) async throws(AlightAccountEmailError) -> AlightAccountEmail {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
    request.setValue("AWSCognitoIdentityProviderService.GetUser", forHTTPHeaderField: "X-Amz-Target")
    let body: Data
    let answer: Data
    let response: URLResponse
    do {
      body = try JSONEncoder().encode(Request(accessToken: accessToken))
      request.httpBody = body
      (answer, response) = try await session.data(for: request)
    } catch {
      throw .unavailable("GetUser request failed: \(error)")
    }
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 400 || status == 401 {
      // Cognito names the refusal in the body's `__type`.
      let kind = String(decoding: answer.prefix(200), as: UTF8.self)
      throw .refused(kind)
    }
    guard status == 200 else { throw .unavailable("GetUser answered HTTP \(status)") }
    let user: User
    do {
      user = try JSONDecoder().decode(User.self, from: answer)
    } catch {
      throw .unavailable("GetUser answer could not be read: \(error)")
    }
    let attributes = Dictionary(user.userAttributes.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
    guard let address = attributes["email"], !address.isEmpty else { throw .missing }
    return AlightAccountEmail(address: address, verified: attributes["email_verified"] == "true")
  }

  private struct Request: Encodable {
    let accessToken: String
    enum CodingKeys: String, CodingKey { case accessToken = "AccessToken" }
  }

  private struct User: Decodable {
    let userAttributes: [Attribute]
    enum CodingKeys: String, CodingKey { case userAttributes = "UserAttributes" }
  }

  private struct Attribute: Decodable {
    let name: String
    let value: String
    enum CodingKeys: String, CodingKey {
      case name = "Name"
      case value = "Value"
    }
  }
}
