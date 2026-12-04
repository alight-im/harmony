import Testing

@testable import HarmonyWorker

/// A key Harmony checks against accepts any key the secret holds, so the old
/// and new tokens overlap while a token is rotated.
@Suite("Account tokens")
struct AccountTokensTests {
  let aliceNew = String(repeating: "n", count: 32)
  let aliceOld = String(repeating: "o", count: 32)
  let bob = String(repeating: "b", count: 40)

  func keys(_ lines: [String]) -> ServerKeys {
    ServerKeys([ServerSecret.accountTokens.variable: SecretKeys(lines)])
  }

  @Test func aTokenFromAnyLineSignsIn() throws {
    let tokens = try AccountTokens(keys: keys(["\(aliceNew)=alice, \(bob)=bob", "\(aliceOld)=alice"]))
    #expect(tokens.account(for: aliceNew) == "alice")
    #expect(tokens.account(for: aliceOld) == "alice")
    #expect(tokens.account(for: bob) == "bob")
    #expect(tokens.account(for: "someone else's token, which is long enough") == nil)
  }

  @Test func aRemovedTokenIsRefusedOnceTheKeysAreReloaded() throws {
    let keys = keys(["\(aliceNew)=alice", "\(aliceOld)=alice"])
    let tokens = try AccountTokens(keys: keys)
    keys.replace(.accountTokens, with: SecretKeys(["\(aliceNew)=alice"]))
    #expect(tokens.account(for: aliceNew) == "alice")
    #expect(tokens.account(for: aliceOld) == nil)
    keys.replace(.accountTokens, with: .none)
    #expect(tokens.account(for: aliceNew) == nil)
  }

  @Test func aMalformedLineIsNamedByFingerprint() throws {
    let line = "short=alice"
    #expect(
      throws: ServerSecretsError.invalidKeys(
        variable: "HARMONY_ACCOUNT_TOKENS",
        reason: "key \(SecretKeys.fingerprint(of: line)) must list token=account pairs, tokens of 32+ characters")
    ) {
      try AccountTokens(keys: keys([line]))
    }
  }
}
