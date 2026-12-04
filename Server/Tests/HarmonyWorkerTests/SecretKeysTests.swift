import Testing

@testable import HarmonyWorker

/// A secret's value is a list of keys, one per line, newest first.
@Suite("Secret keys")
struct SecretKeysTests {
  @Test func aValueListsOneKeyPerLineNewestFirst() {
    let keys = SecretKeys(parsing: "\n  key-new \r\n\nkey-old\nkey-new\n")
    #expect(keys.keys == ["key-new", "key-old"])
    #expect(keys.newest == "key-new")
  }

  @Test func aSingleKeyWithNoNewlineIsAListOfOne() {
    #expect(SecretKeys(parsing: "only-key").keys == ["only-key"])
    #expect(SecretKeys(parsing: " \n ").isEmpty)
  }

  @Test func aKeyIsNamedByTheStartOfItsSHA256() {
    // SHA-256 of "abc" is ba7816bf8f01cfea414140de5dae2223…
    #expect(SecretKeys.fingerprint(of: "abc") == "ba7816bf")
    let keys = SecretKeys(["abc", "abd"])
    #expect(keys.fingerprints.count == 2)
    #expect(keys.fingerprints[0] != keys.fingerprints[1])
    #expect(keys.described == keys.fingerprints.joined(separator: ", "))
    #expect(!keys.described.contains("abc"))
  }
}
