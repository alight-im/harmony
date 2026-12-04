import Foundation
import HarmonyCore
import Testing
@testable import HarmonyApp

@Suite struct SpaceTests {
  @Test func webSessionsFollowAccountAndProfileOnly() {
    let personal = SessionStore.partition(account: "ab", profile: "cd")
    #expect(personal == SessionStore.partition(account: "ab", profile: "cd"))
    #expect(personal != SessionStore.partition(account: "a", profile: "bcd"))
    #expect(personal != SessionStore.partition(account: "other", profile: "cd"))
    #expect(personal != SessionStore.partition(account: "ab", profile: "work"))
  }

  @MainActor @Test func loginUsesStandardHTTPSOnly() throws {
    let allowed = try #require(URL(string: "https://example.org/signin"))
    #expect(BrowserTabController.loginHost(allowed) == allowed.host)
    for address in ["http://example.org", "https://user@example.org", "https://example.org:8080"] {
      let url = try #require(URL(string: address))
      #expect(BrowserTabController.loginHost(url) == nil)
    }
  }

  @Test func movingAcrossHarmonyAI() {
    var library = BrowserIndex()
    let personal = BrowserEntry.Space(id: "personal", profile: "shared", name: "One", order: 1)
    let work = BrowserEntry.Space(id: "work", profile: "shared", name: "Two", order: 2)
    library.insert(.space(personal))
    library.insert(.space(work))
    let start = BrowserStripItem.items(library)
    for changed in BrowserStripItem.space(personal.id).reordered(in: library, by: -1) {
      library.insert(.space(changed))
    }
    #expect(BrowserStripItem.items(library) == [.space(personal.id), .ai, .space(work.id)])
    for changed in BrowserStripItem.space(personal.id).reordered(in: library, by: 1) {
      library.insert(.space(changed))
    }
    #expect(BrowserStripItem.items(library) == start)
  }

  @Test func fullAccessCannotBypassSignIn() throws {
    let window = UUID().uuidString
    let fill = try BrowserRequest(window: window, conversation: "one", arguments: ["signin", "tab"], now: 1)
    let list = try BrowserRequest(window: window, conversation: "one", arguments: ["tabs"], now: 1)
    #expect(fill.needsApproval(fullAccess: true))
    #expect(fill.needsApproval(fullAccess: false))
    #expect(list.needsApproval(fullAccess: false))
    #expect(!list.needsApproval(fullAccess: true))
  }

  @Test func automationCannotCrossWindowsOrOutliveApproval() throws {
    let window = UUID().uuidString
    let command = try BrowserRequest(window: window, conversation: "abc", arguments: ["tabs"], now: 1)
    let message = try command.message(at: 1)
    let row = AppDataRecord(owner: "a", app: message.app, key: message.key, value: message.value, updated: 1)
    #expect(try BrowserRequest.read(row, window: window, now: 2) == command)
    #expect(throws: BrowserFailure.self) { try BrowserRequest.read(row, window: UUID().uuidString, now: 2) }
    #expect(throws: BrowserFailure.self) { try BrowserRequest.read(row, window: window, now: command.expires + 1) }
    let refusal = try command.answer(.failure(BrowserFailure.answeredByBrowser("Denied")), at: 2)
    let result = AppDataRecord(owner: "a", app: refusal.app, key: refusal.key, value: refusal.value, updated: 2)
    #expect(throws: BrowserFailure.self) { try command.result(result) }
  }
}
