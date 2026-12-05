import AlightPaperKit
import HarmonyCore
import Testing
@testable import HarmonyClient

@Suite("Pages during reconnect")
@MainActor
struct PageReconciliationTests {
  @Test func partialAndConfirmed() {
    let page = PageRecord(owner: "a", page: "p", title: "Complete", version: 3, created: 1, updated: 2)
    var partial = page
    partial.title = ""
    #expect(PagesModel.reconciled(previous: [page], incoming: [partial], synced: false) == [page])
    #expect(PagesModel.reconciled(previous: [partial], incoming: [page], synced: true) == [page])
    #expect(PagesModel.reconciled(previous: [page], incoming: [], synced: false) == [page])
    #expect(PagesModel.reconciled(previous: [page], incoming: [], synced: true).isEmpty)
    partial.owner = "b"
    #expect(PagesModel.reconciled(previous: [page], incoming: [partial], synced: false) == [partial])
  }
}
