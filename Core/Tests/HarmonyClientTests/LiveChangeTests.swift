import Testing

@testable import HarmonyClient

struct LiveChangeTests {
  private func decide(
    hasSynced: Bool = true, changed: Int = 1, sinceLast: Duration? = .seconds(1), wasTapped: Bool = false,
    reducesMotion: Bool = false, isOnScreen: Bool = true
  ) -> LiveChange {
    LiveChange.decide(
      hasSynced: hasSynced, changed: changed, sinceLast: sinceLast, wasTapped: wasTapped,
      reducesMotion: reducesMotion, isOnScreen: isOnScreen)
  }

  @Test func eachChangeIsDecided() {
    #expect(decide(hasSynced: false, changed: 40) == .first)
    #expect(decide(changed: 0) == .same)
    #expect(decide(isOnScreen: false) == .same)
    #expect(decide(changed: 8) == .few)
    #expect(decide(changed: 9) == .many)
    #expect(decide(sinceLast: .milliseconds(40)) == .late)
    #expect(decide(sinceLast: .milliseconds(100)) == .few)
    #expect(decide(reducesMotion: true) == .reduced)
  }

  @Test func aTapNeverWaits() {
    #expect(decide(sinceLast: .milliseconds(1), wasTapped: true) == .few)
  }

  @Test func newGoneAndChangedRowsCount() {
    let old = [LiveRow("a", 1), LiveRow("b", 1), LiveRow("c", 1)]
    #expect(LiveChange.changed(from: old, to: old) == 0)
    #expect(LiveChange.changed(from: old, to: [LiveRow("b", 2), LiveRow("c", 1), LiveRow("d", 1)]) == 3)
    #expect(LiveChange.changed(from: old, to: old.reversed()) == 1)
  }
}
