import AlightTokens
import Crypto
import Foundation
import HarmonyAuth
import Testing

@Suite struct WorkIdentityTests {
  private struct Keys: AlightTokenKeyFetching {
    let listing: String
    func fetchKeyListing() async throws -> String { listing }
  }

  @Test func theWorkSubjectOwnsTheAccountAndTheAudienceIsEnforced() async throws {
    let key = Curve25519.Signing.PrivateKey()
    let listing = "device " + AlightTokenBase64URL.encode(key.publicKey.rawRepresentation) + "\n"
    let issuer = "https://accounts.example.com"
    let verifier = AlightAccountTokenVerifier(
      pool: AlightAccountTokenVerifierTests.pool, workIssuer: issuer, workKeys: Keys(listing: listing))
    let now = Int64(Date().timeIntervalSince1970)
    var claims = AlightTokenClaims(
      keyID: "device", issuer: issuer, subject: "person", account: "work", kind: .work,
      organization: "org", client: "harmony", scopes: ["harmony"], session: "device",
      issued: now, expires: now + 300, id: "0123456789abcdef0123456789abcdef")
    let token = try AlightToken.issue(claims, signingWith: key)
    #expect(try await verifier.subject(for: token) == "work")
    claims.client = "cairn"
    let other = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.self) { _ = try await verifier.subject(for: other) }
    claims.client = "harmony"
    claims.scopes = ["cairn"]
    let missingScope = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.self) { _ = try await verifier.subject(for: missingScope) }
    claims.scopes = ["harmony"]
    claims.issuer = "https://another.example.com"
    let wrongIssuer = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.self) { _ = try await verifier.subject(for: wrongIssuer) }
    claims.issuer = issuer
    claims.account = claims.subject
    let invalid = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.invalidSubject) { _ = try await verifier.subject(for: invalid) }
    claims.kind = .personal
    let withOrganization = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.invalidSubject) { _ = try await verifier.subject(for: withOrganization) }
    claims.organization = nil
    claims.links = ["work"]
    let personal = try AlightToken.issue(claims, signingWith: key)
    #expect(try await verifier.subject(for: personal) == "person")
    claims.account = "work"
    let wrongSelection = try AlightToken.issue(claims, signingWith: key)
    await #expect(throws: AlightAccountTokenError.invalidSubject) { _ = try await verifier.subject(for: wrongSelection) }
  }
}
