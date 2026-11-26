import Foundation

/// The parts of a session token (a JWT) a verifier checks.
struct SessionToken: Sendable {
  struct Header: Decodable {
    let alg: String
    let kid: String?
  }

  struct Claims: Decodable {
    let sub: String?
    let iss: String?
    let exp: Int64?
    let nbf: Int64?
    let sts: String?
  }

  let header: Header
  let claims: Claims
  /// `header.claims`, the bytes the signature covers.
  let signedPart: Data
  let signature: Data

  /// Splits and decodes `text`.
  ///
  /// - Throws: `ClerkTokenError.malformed`.
  init(_ text: String) throws(ClerkTokenError) {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3,
          let header = Data(base64URLEncoded: String(parts[0])),
          let claims = Data(base64URLEncoded: String(parts[1])),
          let signature = Data(base64URLEncoded: String(parts[2]))
    else { throw .malformed }
    do {
      self.header = try JSONDecoder().decode(Header.self, from: header)
      self.claims = try JSONDecoder().decode(Claims.self, from: claims)
    } catch {
      throw .malformed
    }
    self.signedPart = Data(parts[0...1].joined(separator: ".").utf8)
    self.signature = signature
  }
}
