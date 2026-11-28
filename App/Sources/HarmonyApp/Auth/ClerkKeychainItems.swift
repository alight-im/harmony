import Foundation
import Logging
import Security

/// The Keychain items Clerk kept when Harmony signed in with Clerk: its
/// device token, cached client and environment, all generic passwords under
/// one service. Once the device's Alight Account is linked they are of no
/// use, so they are deleted, once.
enum ClerkKeychainItems {
  /// The service Clerk's items were stored under.
  #if os(macOS)
    /// On macOS Harmony gave Clerk a service of its own in the login keychain
    /// (the old app shared the bundle identifier).
    static let service = "ai.sunday.harmony.session"
  #else
    static let service = Bundle.main.bundleIdentifier ?? ""
  #endif

  private static let doneKey = "session.clerkKeychainRemoved"
  private static let logger = Logger(label: "harmony.session")

  /// Deletes Clerk's items unless that was done on this device already.
  static func removeOnce(defaults: UserDefaults) {
    guard !defaults.bool(forKey: doneKey), !service.isEmpty else { return }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
    let status = SecItemDelete(query as CFDictionary)
    switch status {
    case errSecSuccess, errSecItemNotFound:
      defaults.set(true, forKey: doneKey)
      logger.info("removed Clerk keychain items", metadata: ["status": "\(status)"])
    default:
      // Left for the next launch to try again; nothing depends on them.
      logger.notice("could not remove Clerk keychain items", metadata: ["status": "\(status)"])
    }
  }
}
