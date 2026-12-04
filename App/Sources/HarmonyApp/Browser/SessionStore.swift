import CryptoKit
import Foundation
import WebKit
import HarmonyCore

/// A WebKit partition belongs to an account and a profile, independently of space selection.
@MainActor
enum SessionStore {
  static func renderer(for tab: BrowserEntry.Tab, profile: String, owner: BrowserStore) -> any PageRenderer {
    let page = BrowserTabController(tab: tab.id, initialURL: tab.url, profile: profile,
      dataStore: dataStore(account: owner.account, profile: profile))
    page.store = owner
    return page
  }

  static func dataStore(account: String, profile: String) -> WKWebsiteDataStore {
    WKWebsiteDataStore(forIdentifier: partition(account: account, profile: profile))
  }

  /// Length-prefix the account to keep component boundaries unambiguous.
  nonisolated static func partition(account: String, profile: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data("\(account.utf8.count):\(account)\(profile)".utf8)))
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
  }
}
