import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite("Browser profiles, navigation and archive")
struct BrowserTests {
  @Test func addressBoundary() throws {
    let query = try #require(BrowserAddress.resolve("white & blue"))
    #expect(URLComponents(string: query)?.queryItems?.first?.value == "white & blue")
    #expect(BrowserAddress.resolve("example.org") == "https://example.org")
    #expect(BrowserAddress.resolve("https://person:secret@example.org") == nil)
    #expect(BrowserAddress.resolve("file:///private") == nil)
    #expect(BrowserAddress.resolve("javascript:alert(1)") == nil)
    #expect(BrowserAddress.resolve(BrowserAddress.settings) == BrowserAddress.settings)
  }

  @Test func favoritesFollowProfiles() {
    var library = BrowserIndex()
    let a = BrowserEntry.Space(id: "a", profile: "p", name: "One", order: 1)
    let b = BrowserEntry.Space(id: "b", profile: "p", name: "Two", order: 2)
    let c = BrowserEntry.Space(id: "c", profile: "q", name: "Three", order: -1)
    var tab = BrowserEntry.Tab(id: "x", placement: .favorite(profile: a.profile), url: "https://example.org", title: "", at: 1)
    library.insert(.tab(tab))
    #expect(library.visible(in: a) == [tab])
    #expect(library.visible(in: b) == [tab])
    #expect(library.visible(in: c).isEmpty)
    #expect(tab.expires(.day) == nil)
    tab.placement = .pinned(space: b.id, folder: nil)
    library.insert(.tab(tab))
    #expect(library.visible(in: a).isEmpty)
    #expect(library.visible(in: b) == [tab])
    #expect(tab.expires(.halfDay) == nil)
    tab.placement = .today(space: a.id)
    #expect(tab.expires(.never) == nil)
    library.insert(.tab(tab))
    #expect(library.visible(in: b).isEmpty)
    #expect(library.visible(in: a) == [tab])
  }

  @Test func archiveAndRestore() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica("anna")
    let live = try ValueEncoder().encode(AppDataQuery(app: BrowserEntry.live))
    let (active, _) = try await harness.subscribe(replica, .appData, live)
    let (archive, _) = try await harness.subscribe(replica, .browserArchive)
    let tab = BrowserEntry.Tab(id: "x", placement: .today(space: "a"), url: "https://example.org", title: "", at: 100)
    let value = try BrowserEntry.tab(tab).save(at: tab.active).value
    let at = try #require(tab.expires(.halfDay))
    func apply(_ change: BrowserChange) async throws -> [ReplicaEvent] {
      _ = try await replica.mutate(name: HarmonyMutationName.browserChange.rawValue,
        arguments: try ValueEncoder().encode(change))
      return try await harness.sync(replica)
    }
    _ = try await apply(.put(value: value, previous: nil, at: tab.active))
    let early = try await apply(.archive(id: tab.id, previous: value, automatic: true, at: at - 1))
    #expect(SyncHarness.latest(archive, in: early) == nil)
    let moved = try await apply(.archive(id: tab.id, previous: value, automatic: true, at: at))
    let archived = try ValueDecoder().decode([AppDataRecord].self, from: #require(SyncHarness.latest(archive, in: moved)))
    let row = try #require(archived.first)
    #expect(try BrowserEntry(row: row) == .tab(tab))
    let other = try await harness.replica("bea")
    let (_, hidden) = try await harness.subscribe(other, .browserArchive)
    #expect(try ValueDecoder().decode([AppDataRecord].self, from: #require(hidden)).isEmpty)
    let restored = try await apply(.restore(key: row.dataKey, at: at + 1))
    let opened = try ValueDecoder().decode([AppDataRecord].self, from: #require(SyncHarness.latest(active, in: restored)))
    var expected = tab
    expected.active = at + 1
    #expect(try BrowserEntry(row: #require(opened.first)) == .tab(expected))
    let stale = try await apply(.archive(id: tab.id, previous: value, automatic: true, at: at * 3))
    #expect(SyncHarness.latest(archive, in: stale) == nil)
    await harness.close()
  }

  @Test func indexedLookupAtScale() {
    var library = BrowserIndex()
    let selected = BrowserEntry.Space(id: "wanted", profile: "p", name: "", order: 1)
    let page = BrowserEntry.Tab(id: "match", placement: .today(space: selected.id), url: "https://example.org", title: "", at: 0)
    library.insert(.tab(page))
    for i in 0..<100_000 {
      library.insert(.tab(.init(id: "\(i)", placement: .today(space: "other"), url: page.url, title: "", at: Int64(i))))
    }
    let duration = ContinuousClock().measure {
      for _ in 0..<1_000 { #expect(library.visible(in: selected) == [page]) }
    }
    print("Selected space lookup \(duration)")
  }
}
