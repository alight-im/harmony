import Testing

@testable import HarmonyApp

struct ShortcutOrderTests {
  @Test func movingShortcutsPreservesHiddenCardsAndOrderAcrossLaunches() {
    let initial = MoreOrder(saved: ["paper", "app/aven", "work", "projects"])
    let moved = initial.moving(["projects", "app/aven"], before: "paper")
    let edited = MoreOrder(visible: moved, hidden: ["work"])
    let loaded = MoreOrder(saved: edited.saved)
    #expect(loaded.visible == ["app/aven", "projects", "paper"])
    #expect(loaded.hidden == ["work"])
    #expect(loaded.moving(["app/aven"], before: nil) == ["projects", "paper", "app/aven"])
    #expect(loaded.moving(["projects"], before: "work") == loaded.visible)
    let restored = MoreOrder(visible: loaded.visible + ["work"], hidden: [])
    #expect(MoreOrder(saved: restored.saved).visible.last == "work")
  }

  @Test func reorderAcrossALargeCatalog() {
    let ids = (0..<10_000).map { "app/\($0)" }
    let order = MoreOrder(visible: ids, hidden: [])
    let start = ContinuousClock.now
    let moved = order.moving([ids.last!], before: ids.first)
    print("Shortcut reorder took \(start.duration(to: .now))")
    #expect(moved.first == ids.last)
    #expect(moved.dropFirst().elementsEqual(ids.dropLast()))
  }
}
