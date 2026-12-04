import AlightAccount
import AlightUIOutsiderUI
import Foundation
import Logging
import Security

/// Chooses the Keychain group the device's Alight Account is kept in.
///
/// Every Alight app signed by team F3U5976KWH lists the shared group in its
/// entitlements, which is how signing in once signs in every app. A build
/// signed otherwise (an IPA re-signed by another team) cannot reach that
/// group; it keeps the account in its own default group instead, so sign-in
/// still works there, unshared, rather than failing.
enum AlightAccountKeychainGroup {
  private static let logger = Logger(label: "harmony.session")

  /// The shared group when this build may use it, else its own group.
  static func usable() -> String {
    let shared = AlightAccountConfiguration.sharedKeychainAccessGroup
    let probe: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.sundaycloud.alight.account",
      kSecAttrAccessGroup as String: shared,
      kSecUseDataProtectionKeychain as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    let status = SecItemCopyMatching(probe as CFDictionary, nil)
    guard status == errSecMissingEntitlement else { return shared }
    guard let own = ownGroup() else {
      logger.error("no keychain group for the Alight Account", metadata: ["shared": "\(shared)"])
      return shared
    }
    logger.notice("the shared Alight Account group is not entitled; using the app's own", metadata: ["group": "\(own)"])
    return own
  }

  /// The app's default access group (`<team>.<bundle id>`), read back from
  /// an item written without one.
  private static func ownGroup() -> String? {
    let item: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "ai.sunday.harmony.keychain-group-probe",
      kSecAttrAccount as String: "probe",
      kSecUseDataProtectionKeychain as String: true,
    ]
    var adding = item
    adding[kSecReturnAttributes as String] = true
    adding[kSecValueData as String] = Data()
    var attributes: CFTypeRef?
    var status = SecItemAdd(adding as CFDictionary, &attributes)
    if status == errSecDuplicateItem {
      var lookup = item
      lookup[kSecReturnAttributes as String] = true
      status = SecItemCopyMatching(lookup as CFDictionary, &attributes)
    }
    guard status == errSecSuccess, let found = attributes as? [String: Any] else {
      logger.error("keychain group probe failed", metadata: ["status": "\(status)"])
      return nil
    }
    return found[kSecAttrAccessGroup as String] as? String
  }
}
