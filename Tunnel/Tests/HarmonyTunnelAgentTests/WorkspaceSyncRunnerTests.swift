#if os(macOS)
import Testing

@testable import HarmonyTunnelAgent

@Suite("Workspace sync routing")
struct WorkspaceSyncRunnerTests {
  private actor Backend {
    let cairn: WorkspaceSyncRunner.Result
    let git: WorkspaceSyncRunner.Result
    var called: [String] = []

    init(cairn: WorkspaceSyncRunner.Result, git: WorkspaceSyncRunner.Result) {
      self.cairn = cairn
      self.git = git
    }

    func sync(_ app: String) -> WorkspaceSyncRunner.Result {
      called.append(app)
      return app == "cairn" ? cairn : git
    }
  }

  @Test("Git runs only when Cairn says the folder is not a workspace")
  func gitFallback() async throws {
    let backend = Backend(
      cairn: .init(exitCode: 1, output: "folder is not inside a Cairn workspace"),
      git: .init(exitCode: 0, output: "Already up to date."))
    let output = try await WorkspaceSyncRunner.run(installed: ["cairn", "git"]) { await backend.sync($0) }
    #expect(output.contains("Git"))
    #expect(await backend.called == ["cairn", "git"])
  }

  @Test("a Cairn conflict is reported rather than falling back to Git")
  func conflict() async {
    let backend = Backend(
      cairn: .init(exitCode: 1, output: "sync conflict in file"),
      git: .init(exitCode: 0, output: ""))
    await #expect(throws: WorkspaceSyncRunner.Failure.command("Cairn", 1, "sync conflict in file")) {
      try await WorkspaceSyncRunner.run(installed: ["cairn", "git"]) { await backend.sync($0) }
    }
    #expect(await backend.called == ["cairn"])
  }
}
#endif
