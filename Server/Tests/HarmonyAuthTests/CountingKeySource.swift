import CryptoExtras
import HarmonyAuth

/// A key source that counts how often it is asked.
actor CountingKeySource: SigningKeySource {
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
