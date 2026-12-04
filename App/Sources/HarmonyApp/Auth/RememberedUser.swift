import CryptoKit
import Foundation

/// A previously verified owner is usable offline only for the same
/// credential on the same server. An email or a person's subject alone
/// cannot distinguish their personal account from a linked work account.
struct RememberedUser {
  let defaults: UserDefaults
  private let key = "session.user"

  /// Sign-in hint for people who used Clerk. It never authorizes a replica.
  var previousEmail: String? {
    guard let fields = defaults.dictionary(forKey: key), fields["subject"] == nil else { return nil }
    return fields["email"] as? String
  }

  /// Keep only a one-way fingerprint of the credential in preferences.
  static func fingerprint(_ token: String) -> Data {
    Data(SHA256.hash(data: Data(token.utf8)))
  }

  func owner(for request: LinkRequest, fingerprint: Data) -> String? {
    guard let fields = defaults.dictionary(forKey: key),
          fields["subject"] as? String == request.subject,
          fields["base"] as? String == request.base.absoluteString,
          fields["fingerprint"] as? Data == fingerprint,
          let owner = fields["id"] as? String, !owner.isEmpty else { return nil }
    return owner
  }

  func save(_ user: HarmonyUser, fingerprint: Data) {
    defaults.set([
      "id": user.id, "subject": user.request.subject,
      "base": user.request.base.absoluteString, "fingerprint": fingerprint,
    ] as [String: Any], forKey: key)
  }

  func clear() {
    defaults.removeObject(forKey: key)
  }
}
