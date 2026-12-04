import CryptoExtras
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An outside identity provider's published JSON Web Key Set (RFC 7517),
/// fetched over HTTPS: the Cognito user pool behind older Alight Account
/// access tokens and the model providers whose sign-ins return ID tokens.
///
/// The key set is JSON because those providers publish it so; it is decoded
/// here, at the boundary, and nothing past this type sees JSON.
public struct PublishedKeySet: SigningKeySource {
  private let url: URL
  private let session: URLSession

  /// Fetches the key set at `url` with `session`.
  public init(url: URL, session: URLSession = .shared) {
    self.url = url
    self.session = session
  }

  /// The key set's RSA keys, by key id; keys of other types are skipped.
  ///
  /// - Throws: The fetch's error, `KeySetError` for an unexpected answer or
  ///   key, or the decoding error when the body is not a key set.
  public func signingKeys() async throws -> [String: _RSA.Signing.PublicKey] {
    var request = URLRequest(url: url)
    request.timeoutInterval = 15
    let (body, response) = try await session.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode
    guard status == 200 else { throw KeySetError.unexpectedStatus(status) }
    let keySet = try JSONDecoder().decode(KeySet.self, from: body)
    var keys: [String: _RSA.Signing.PublicKey] = [:]
    for key in keySet.keys where key.kty == "RSA" {
      guard let id = key.kid, let n = key.n.flatMap(Data.init(base64URLEncoded:)),
            let e = key.e.flatMap(Data.init(base64URLEncoded:))
      else { throw KeySetError.incompleteKey(id: key.kid) }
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
