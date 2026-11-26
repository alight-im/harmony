import Foundation
import Testing

@testable import HarmonyWorker

/// Experimental bash-mode commands run on the server with bounded, combined output
/// (docs/BASH_MODE.md).
@Suite("Bash commands")
struct BashCommandTests {
  @Test("stdout and stderr are one stream, with a non-zero exit as a result")
  func combinedOutputAndExitStatus() async throws {
    let (progressEvents, progress) = AsyncStream.makeStream(of: String.self)
    let result = try await BashCommand.run(command: "printf out; printf err >&2; exit 7", timeout: 5) { chunk in
      progress.yield(chunk)
    }
    progress.finish()

    var reported = ""
    for await chunk in progressEvents { reported += chunk }
    #expect(result.firstLine == "exit 7")
    #expect(result.output == "outerr")
    #expect(reported == result.output)
  }

  @Test("the timeout stops the command and names itself in the result")
  func timeout() async throws {
    let result = try await BashCommand.run(command: "printf before; while :; do :; done", timeout: 1) { _ in }
    #expect(result.firstLine == "timed out after 1 seconds")
    #expect(result.output.hasPrefix("before"))
  }

  @Test("a timed-out shell does not wait for a child that inherited its output")
  func timeoutDoesNotWaitForOutputHolders() async throws {
    let clock = ContinuousClock()
    let start = clock.now
    let result = try await BashCommand.run(command: "sleep 3 & wait", timeout: 1, progress: { _ in })
    #expect(result.firstLine == "timed out after 1 seconds")
    #expect(clock.now - start < .seconds(2))
  }

}
