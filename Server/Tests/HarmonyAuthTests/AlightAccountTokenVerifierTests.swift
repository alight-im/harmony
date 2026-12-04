import Crypto
import CryptoExtras
import Foundation
import HarmonyAuth
import Testing

@Suite("Alight Account access tokens")
struct AlightAccountTokenVerifierTests {
  static let pool = AlightAccountPool(
    issuer: "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_testPool", clientIDs: ["firstpartyclient"])!
  static let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test("a pool is named by its Cognito issuer and accepted clients")
  func poolFromIssuer() throws {
    let pool = try #require(AlightAccountPool(
      issuer: "https://cognito-idp.eu-west-2.amazonaws.com/eu-west-2_abc", clientIDs: ["a1", " ", "b2 "]))
    #expect(pool.region == "eu-west-2")
    #expect(pool.clientIDs == ["a1", "b2"])
    #expect(pool.keySetURL.absoluteString == "https://cognito-idp.eu-west-2.amazonaws.com/eu-west-2_abc/.well-known/jwks.json")
    #expect(pool.userAPI.absoluteString == "https://cognito-idp.eu-west-2.amazonaws.com/")
    #expect(AlightAccountPool(issuer: "https://evil.example/eu-west-2_abc", clientIDs: ["a1"]) == nil)
    #expect(AlightAccountPool(issuer: "http://cognito-idp.us-east-1.amazonaws.com/p", clientIDs: ["a1"]) == nil)
    #expect(AlightAccountPool(issuer: "https://cognito-idp.us-east-1.amazonaws.com/p", clientIDs: []) == nil)
  }

  @Test("a current, signed access token signs in as its subject")
  func validToken() async throws {
    let signer = try AccessTokenSigner()
    #expect(try await signer.verifier().subject(for: signer.token(Self.claims())) == "8a1b-subject")
  }

  @Test("tokens that fail a check are refused with the reason", arguments: [
    (Claims.edit { $0["exp"] = 1_800_000_000 - 60 }, AlightAccountTokenError.expired),
    (Claims.edit { $0["iss"] = "https://cognito-idp.us-east-1.amazonaws.com/us-east-1_other" }, .wrongIssuer),
    (Claims.edit { $0["token_use"] = "id" }, .notAnAccessToken),
    (Claims.edit { $0["client_id"] = "someoneelse" }, .wrongClient),
    (Claims.edit { $0["sub"] = "" }, .invalidSubject),
  ])
  func refusedClaims(edit: Claims, reason: AlightAccountTokenError) async throws {
    let signer = try AccessTokenSigner()
    await #expect(throws: reason) {
      try await signer.verifier().subject(for: signer.token(edit.apply(to: Self.claims())))
    }
  }

  @Test("a token signed by another key is refused")
  func forgedSignature() async throws {
    let signer = try AccessTokenSigner()
    let forger = try AccessTokenSigner()
    await #expect(throws: AlightAccountTokenError.invalidSignature) {
      try await signer.verifier().subject(for: forger.token(Self.claims()))
    }
  }

  @Test("a malformed or non-RS256 token is refused")
  func malformed() async throws {
    let signer = try AccessTokenSigner()
    await #expect(throws: AlightAccountTokenError.malformed) { try await signer.verifier().subject(for: "a.b") }
    await #expect(throws: AlightAccountTokenError.unsupportedAlgorithm) {
      try await signer.verifier().subject(for: signer.token(Self.claims(), algorithm: "HS256"))
    }
  }

  @Test("a token from another issuer is refused without fetching the pool's keys")
  func otherIssuerFetchesNoKeys() async throws {
    let signer = try TokenSigner()
    let source = CountingKeySource(keys: [signer.id: signer.key.publicKey])
    let verifier = AlightAccountTokenVerifier(pool: Self.pool, source: source, now: { Self.now })
    var claims = Self.claims()
    claims["iss"] = "https://issuer.example"
    let token = try signer.token(claims)
    await #expect(throws: AlightAccountTokenError.wrongIssuer) { try await verifier.subject(for: token) }
    #expect(await source.fetches == 0)
  }

  static func claims() -> [String: any Sendable] {
    [
      "sub": "8a1b-subject", "iss": pool.issuer.absoluteString, "exp": 1_800_000_000 + 600,
      "token_use": "access", "client_id": "firstpartyclient", "scope": "aws.cognito.signin.user.admin",
    ]
  }
}

/// Signs test access tokens with a fresh RSA key published under one key id.
struct AccessTokenSigner {
  let signer: TokenSigner

  init() throws {
    signer = try TokenSigner()
  }

  func verifier() -> AlightAccountTokenVerifier {
    AlightAccountTokenVerifier(
      pool: AlightAccountTokenVerifierTests.pool,
      source: CountingKeySource(keys: [signer.id: signer.key.publicKey]),
      now: { AlightAccountTokenVerifierTests.now }
    )
  }

  func token(_ claims: [String: any Sendable], algorithm: String = "RS256") throws -> String {
    try signer.token(claims, algorithm: algorithm)
  }
}
