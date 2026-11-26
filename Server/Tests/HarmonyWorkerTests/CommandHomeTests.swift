import Testing
@testable import HarmonyWorker

/// Commands spread across live members by a stable hash of their id.
@Suite("Command placement")
struct CommandHomeTests {
  @Test("a command always maps to the same member of the same list")
  func stable() {
    let members = ["a", "b", "c"]
    let first = CommandHome.member(for: "command-1", among: members)
    #expect(first != nil)
    #expect(CommandHome.member(for: "command-1", among: members) == first)
  }

  @Test("no live members means no home")
  func empty() {
    #expect(CommandHome.member(for: "command-1", among: []) == nil)
  }

  @Test("ids spread over every member")
  func spread() {
    let members = ["a", "b", "c"]
    let homes = Set((0..<300).compactMap { CommandHome.member(for: "command-\($0)", among: members) })
    #expect(homes == Set(members))
  }
}
