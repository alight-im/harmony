import Testing

@testable import HarmonyHSR

@Suite struct HSRLoginEnvironmentTests {
  /// The login shell's PATH reaches commands, not the launch agent's bare one:
  /// on a machine whose login shell sets PATH, it is read and non-empty.
  @Test func theLoginShellsEnvironmentIsRead() throws {
    let environment = try HSRLoginEnvironment.read().get()
    #expect(!(environment["PATH"] ?? "").isEmpty)
    #expect(environment["HOME"] != nil)
  }
}
