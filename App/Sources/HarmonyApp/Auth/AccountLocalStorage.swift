import Foundation

/// Device preferences and drafts that belong to one Harmony account.
@MainActor
struct AccountLocalStorage {
  private static let legacyOwnerKey = "harmony.localStorage.legacyOwner"
  private let ownerID: String?
  private let defaults: UserDefaults

  /// The first opened account owns items written before account switching.
  init(ownerID: String?, defaults: UserDefaults = .standard) {
    self.ownerID = ownerID
    self.defaults = defaults
    if let ownerID, defaults.string(forKey: Self.legacyOwnerKey) == nil {
      defaults.set(ownerID, forKey: Self.legacyOwnerKey)
    }
  }

  /// Reads a value, migrating the previous unscoped value only for its owner.
  func string(forKey key: String) -> String? {
    let scoped = scopedKey(key)
    if let value = defaults.string(forKey: scoped) { return value }
    guard scoped != key, ownsLegacyValues, let value = defaults.string(forKey: key) else { return nil }
    set(value, forKey: key)
    return value
  }

  /// Writes or clears a string for this account.
  func set(_ value: String?, forKey key: String) {
    let scoped = scopedKey(key)
    defaults.set(value, forKey: scoped)
    if scoped != key, ownsLegacyValues { defaults.removeObject(forKey: key) }
  }

  private var ownsLegacyValues: Bool {
    ownerID == defaults.string(forKey: Self.legacyOwnerKey)
  }

  private func scopedKey(_ key: String) -> String {
    guard let ownerID else { return key }
    return "harmony.account.\(ownerID).\(key)"
  }
}
