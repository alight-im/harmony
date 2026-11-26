import CryptoExtras
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where a verifier gets a Clerk instance's signing keys.
public protocol ClerkKeySource: Sendable {
  /// The instance's current RSA signing keys, by key id (`kid`).
  func signingKeys() async throws -> [String: _RSA.Signing.PublicKey]
}

/// The instance's published JSON Web Key Set, fetched over HTTPS.
///
/// The key set is JSON because Clerk publishes it so; it is decoded here, at
/// the boundary, and nothing past this type sees JSON.
public struct ClerkKeySetEndpoint: ClerkKeySource {
  private let url: URL
  private let session: URLSession

  /// Fetches `issuer`'s key set with `session`.
  public init(issuer: ClerkIssuer, session: URLSession = .shared) {
    self.init(url: issuer.keySetURL, session: session)
  }

  /// Fetches the key set at `url` with `session`; model providers' sign-ins
  /// publish theirs in the same format.
  public init(url: URL, session: URLSession = .shared) {
    self.url = url
    self.session = session
  }

  public func signingKeys() async throws -> [String: _RSA.Signing.PublicKey] {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    let (body, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw ClerkTokenError.keysUnavailable
    }
    let keySet = try JSONDecoder().decode(KeySet.self, from: body)
    var keys: [String: _RSA.Signing.PublicKey] = [:]
    for key in keySet.keys where key.kty == "RSA" {
      guard let id = key.kid, let n = key.n.flatMap(Data.init(base64URLEncoded:)),
            let e = key.e.flatMap(Data.init(base64URLEncoded:))
      else { throw ClerkTokenError.keysUnavailable }
      keys[id] = try _RSA.Signing.PublicKey(n: n, e: e)
    }
    return keys
  }

  private struct KeySet: Decodable {
    let keys: [Key]
  }

  private struct Key: Decodable {
    let kty: String
    let kid: String?
    let n: String?
    let e: String?
  }
}
