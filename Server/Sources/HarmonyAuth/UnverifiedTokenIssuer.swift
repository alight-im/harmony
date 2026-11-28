import Foundation

/// The `iss` a JWT claims, read without checking anything, only to choose
/// which verifier checks it. Never an identity on its own.
public enum UnverifiedTokenIssuer {
  /// The `iss` claim of `token`; nil when the token has none.
  ///
  /// - Throws: `ClerkTokenError.malformed` when `token` is not a JWT.
  public static func issuer(of token: String) throws(ClerkTokenError) -> String? {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, let claims = Data(base64URLEncoded: String(parts[1])) else { throw .malformed }
    struct Claims: Decodable { let iss: String? }
    do {
      return try JSONDecoder().decode(Claims.self, from: claims).iss
    } catch {
      throw .malformed
    }
  }
}
