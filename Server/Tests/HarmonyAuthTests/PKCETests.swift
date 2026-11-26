import HarmonyAuth
import Testing

@Suite("PKCE")
struct PKCETests {
  @Test("the challenge is the verifier's SHA-256 in unpadded base64url")
  func knownChallenge() {
    // SHA-256("abc") is ba7816bf…f20015ad; its digest holds both `+` and `/`.
    let pkce = PKCE(verifier: "abc", state: "s", nonce: "n")
    #expect(pkce.challenge == "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0")
  }

  @Test("fresh values are long, URL-safe and never repeat")
  func fresh() {
    let first = PKCE()
    let second = PKCE()
    #expect(first.verifier.count >= 43)
    #expect(first.verifier != second.verifier && first.state != second.state && first.nonce != second.nonce)
    #expect(first.verifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
  }
}
