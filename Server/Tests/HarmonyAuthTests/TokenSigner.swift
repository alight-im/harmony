import Crypto
import CryptoExtras
import Foundation

/// Signs test tokens with a fresh RSA key published under one key id.
struct TokenSigner {
  let key: _RSA.Signing.PrivateKey
  let id = "ins_test_key"

  init() throws {
    key = try _RSA.Signing.PrivateKey(keySize: .bits2048)
  }

  func token(_ claims: [String: any Sendable], algorithm: String = "RS256") throws -> String {
    let header = try JSONSerialization.data(withJSONObject: ["alg": algorithm, "kid": id, "typ": "JWT"])
    let body = try JSONSerialization.data(withJSONObject: claims)
    let signed = "\(header.base64URL).\(body.base64URL)"
    let signature = try key.signature(for: SHA256.hash(data: Data(signed.utf8)), padding: .insecurePKCS1v1_5)
    return "\(signed).\(signature.rawRepresentation.base64URL)"
  }
}
