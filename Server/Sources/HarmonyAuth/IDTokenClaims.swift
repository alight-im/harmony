import Foundation

/// The claims of an OpenID Connect ID token that a sign-in checks.
struct IDTokenClaims: Decodable, Sendable {
  let iss: String?
  /// One audience or several.
  let aud: [String]
  let exp: Int64?
  let nonce: String?
  let email: String?

  private enum CodingKeys: String, CodingKey {
    case iss, aud, exp, nonce, email
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    iss = try container.decodeIfPresent(String.self, forKey: .iss)
    do {
      aud = try container.decodeIfPresent([String].self, forKey: .aud) ?? []
    } catch DecodingError.typeMismatch {
      // One audience is a string, not a one-element array.
      aud = [try container.decode(String.self, forKey: .aud)]
    }
    exp = try container.decodeIfPresent(Int64.self, forKey: .exp)
    nonce = try container.decodeIfPresent(String.self, forKey: .nonce)
    email = try container.decodeIfPresent(String.self, forKey: .email)
  }
}
