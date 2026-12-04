import Foundation
import Testing

@testable import HarmonyApp

@MainActor
@Suite struct AccountLocalStorageTests {
  @Test func switchingAccountsKeepsLegacyDraftAndNewDraftsPrivate() throws {
    let name = "harmony-account-local-storage-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let key = "composer.draft.new.chat.none"
    defaults.set("saved before switching accounts", forKey: key)
    let personal = AccountLocalStorage(ownerID: "personal", defaults: defaults)
    let work = AccountLocalStorage(ownerID: "work", defaults: defaults)

    #expect(work.string(forKey: key) == nil)
    #expect(personal.string(forKey: key) == "saved before switching accounts")
    work.set("work draft", forKey: key)
    personal.set(nil, forKey: key)

    #expect(personal.string(forKey: key) == nil)
    #expect(work.string(forKey: key) == "work draft")
  }
}
