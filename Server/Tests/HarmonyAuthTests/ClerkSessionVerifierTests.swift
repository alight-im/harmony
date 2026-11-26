import Crypto
import CryptoExtras
import Foundation
import HarmonyAuth
import Testing

@Suite("Clerk session tokens")
struct ClerkSessionVerifierTests {
  static let issuer = ClerkIssuer(url: URL(string: "https://funny-skink-8095.clerk.accounts.dev")!)
  static let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test("a publishable key names its Frontend API")
  func issuerFromKey() {
    let issuer = ClerkIssuer(publishableKey: "pk_test_ZnVubnktc2tpbmstODA5NS5jbGVyay5hY2NvdW50cy5kZXYk")
    #expect(issuer?.url.absoluteString == "https://funny-skink-8095.clerk.accounts.dev")
    #expect(ClerkIssuer(publishableKey: "sk_test_abc") == nil)
    #expect(ClerkIssuer(publishableKey: "pk_test_bm8tZG9sbGFy") == nil)
  }

  @Test("a current, signed token signs in as its user")
  func validToken() async throws {
    let signer = try TokenSigner()
    let verifier = signer.verifier()
    let account = try await verifier.account(for: signer.token(Self.claims()))
    #expect(account == "user_2abcDEF")
  }

  @Test("tokens that fail a check are refused with the reason", arguments: [
    (Claims.edit { $0["exp"] = 1_800_000_000 - 60 }, ClerkTokenError.expired),
    (Claims.edit { $0["nbf"] = 1_800_000_000 + 60 }, .notYetValid),
    (Claims.edit { $0["iss"] = "https://evil.example" }, .wrongIssuer),
    (Claims.edit { $0["sts"] = "pending" }, .pendingSession),
    (Claims.edit { $0["sub"] = "user/../admin" }, .invalidSubject),
  ])
  func refusedClaims(edit: Claims, reason: ClerkTokenError) async throws {
    let signer = try TokenSigner()
    await #expect(throws: reason) {
      try await signer.verifier().account(for: signer.token(edit.apply(to: Self.claims())))
    }
  }

  @Test("a token signed by another key is refused")
  func forgedSignature() async throws {
    let signer = try TokenSigner()
    let forger = try TokenSigner()
    await #expect(throws: ClerkTokenError.invalidSignature) {
      try await signer.verifier().account(for: forger.token(Self.claims()))
    }
  }

  @Test("a token expired under ten seconds ago is still accepted (leeway)")
  func leeway() async throws {
    let signer = try TokenSigner()
    let account = try await signer.verifier().account(for: signer.token(Claims.edit { $0["exp"] = 1_800_000_000 - 5 }.apply(to: Self.claims())))
    #expect(account == "user_2abcDEF")
  }

  @Test("an unknown key id refetches the key set at most once a minute")
  func refetchLimit() async throws {
    let signer = try TokenSigner()
    let source = CountingKeySource(keys: [:])
    let verifier = ClerkSessionVerifier(issuer: Self.issuer, source: source, now: { Self.now })
    for _ in 0..<3 {
      await #expect(throws: ClerkTokenError.unknownKey) {
        try await verifier.account(for: signer.token(Self.claims()))
      }
    }
    #expect(await source.fetches == 1)
  }

  @Test("a malformed or non-RS256 token is refused")
  func malformed() async throws {
    let signer = try TokenSigner()
    await #expect(throws: ClerkTokenError.malformed) { try await signer.verifier().account(for: "not.a-token") }
    await #expect(throws: ClerkTokenError.unsupportedAlgorithm) {
      try await signer.verifier().account(for: signer.token(Self.claims(), algorithm: "HS256"))
    }
  }

  static func claims() -> [String: any Sendable] {
    ["sub": "user_2abcDEF", "iss": issuer.url.absoluteString, "exp": 1_800_000_000 + 60, "nbf": 1_800_000_000 - 1, "sts": "active"]
  }
}

/// A change to a test token's claims.
struct Claims: Sendable, CustomTestStringConvertible {
  let change: @Sendable (inout [String: any Sendable]) -> Void
  let testDescription: String

  static func edit(_ change: @escaping @Sendable (inout [String: any Sendable]) -> Void, _ label: String = #function) -> Claims {
    Claims(change: change, testDescription: label)
  }

  func apply(to claims: [String: any Sendable]) -> [String: any Sendable] {
    var claims = claims
    change(&claims)
    return claims
  }
}

/// Signs test tokens with a fresh RSA key published under one key id.
struct TokenSigner {
  let key: _RSA.Signing.PrivateKey
  let id = "ins_test_key"

  init() throws {
    key = try _RSA.Signing.PrivateKey(keySize: .bits2048)
  }

  func verifier() -> ClerkSessionVerifier {
    ClerkSessionVerifier(
      issuer: ClerkSessionVerifierTests.issuer,
      source: CountingKeySource(keys: [id: key.publicKey]),
      now: { ClerkSessionVerifierTests.now }
    )
  }

  func token(_ claims: [String: any Sendable], algorithm: String = "RS256") throws -> String {
    let header = try JSONSerialization.data(withJSONObject: ["alg": algorithm, "kid": id, "typ": "JWT"])
    let body = try JSONSerialization.data(withJSONObject: claims)
    let signed = "\(header.base64URL).\(body.base64URL)"
    let signature = try key.signature(for: SHA256.hash(data: Data(signed.utf8)), padding: .insecurePKCS1v1_5)
    return "\(signed).\(signature.rawRepresentation.base64URL)"
  }
}

/// A key source that counts how often it is asked.
actor CountingKeySource: ClerkKeySource {
  private let keys: [String: _RSA.Signing.PublicKey]
  private(set) var fetches = 0

  init(keys: [String: _RSA.Signing.PublicKey]) {
    self.keys = keys
  }

  func signingKeys() async throws -> [String: _RSA.Signing.PublicKey] {
    fetches += 1
    return keys
  }
}

extension Data {
  var base64URL: String {
    base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
  }
}
