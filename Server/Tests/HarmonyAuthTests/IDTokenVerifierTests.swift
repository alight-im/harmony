import Crypto
import CryptoExtras
import Foundation
import HarmonyAuth
import Testing

/// OpenAI's sign-in ID tokens are checked before a login is saved
/// (docs/DATA.md, Model logins).
@Suite("Model sign-in ID tokens")
struct IDTokenVerifierTests {
  static let issuer = "https://auth.openai.com"
  static let client = "oaiapp_test"
  static let nonce = "n-0S6_WzA2Mj"
  static let now = Date(timeIntervalSince1970: 1_800_000_000)

  static func claims() -> [String: any Sendable] {
    ["iss": issuer, "aud": client, "exp": 1_800_000_000 + 3600, "nonce": nonce, "email": "person@example.com"]
  }

  static func verifier(_ signer: TokenSigner) -> IDTokenVerifier {
    IDTokenVerifier(issuer: issuer, source: CountingKeySource(keys: [signer.id: signer.key.publicKey]), now: { now })
  }

  @Test("a signed token for this client and sign-in names its email")
  func accepted() async throws {
    let signer = try TokenSigner()
    let email = try await Self.verifier(signer).email(in: signer.token(Self.claims()), audience: Self.client, nonce: Self.nonce)
    #expect(email == "person@example.com")
  }

  @Test("an audience list that names the client is accepted")
  func audienceList() async throws {
    let signer = try TokenSigner()
    var claims = Self.claims()
    claims["aud"] = ["https://api.openai.com/v1", Self.client]
    let email = try await Self.verifier(signer).email(in: signer.token(claims), audience: Self.client, nonce: Self.nonce)
    #expect(email == "person@example.com")
  }

  @Test("tokens that fail a check are refused with the reason", arguments: [
    ("aud", "oaiapp_other", IDTokenError.wrongAudience),
    ("nonce", "replayed", .wrongNonce),
    ("iss", "https://evil.example", .wrongIssuer),
    ("email", "", .missingEmail),
  ])
  func refused(field: String, value: String, reason: IDTokenError) async throws {
    let signer = try TokenSigner()
    var claims = Self.claims()
    claims[field] = value
    let token = try signer.token(claims)
    await #expect(throws: reason) {
      try await Self.verifier(signer).email(in: token, audience: Self.client, nonce: Self.nonce)
    }
  }

  @Test("an expired token is refused")
  func expired() async throws {
    let signer = try TokenSigner()
    var claims = Self.claims()
    claims["exp"] = 1_800_000_000 - 3600
    let token = try signer.token(claims)
    await #expect(throws: IDTokenError.expired) {
      try await Self.verifier(signer).email(in: token, audience: Self.client, nonce: Self.nonce)
    }
  }

  @Test("a token signed by another key is refused")
  func forged() async throws {
    let signer = try TokenSigner()
    let token = try TokenSigner().token(Self.claims())
    await #expect(throws: IDTokenError.invalidSignature) {
      try await Self.verifier(signer).email(in: token, audience: Self.client, nonce: Self.nonce)
    }
  }
}
