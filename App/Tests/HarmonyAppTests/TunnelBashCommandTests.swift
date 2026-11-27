#if os(macOS)
import Foundation
import Testing

@testable import HarmonyTunnelAgent

/// Bash-mode commands run on the computer by its tunnel agent, in the Work
/// folder, with bounded, combined output (docs/BASH_MODE.md).
@Suite("Tunnel bash commands")
struct TunnelBashCommandTests {
  /// Collects the live output chunks a command hands on.
  static func collecting() -> (AsyncStream<Data>, @Sendable (Data) -> Void) {
    let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
    return (stream, { continuation.yield($0) })
  }

  @Test("stdout and stderr are one stream, with a non-zero exit as a result")
  func combinedOutputAndExitStatus() async throws {
    let (stream, output) = Self.collecting()
    let directory = FileManager.default.temporaryDirectory
    let result = try await TunnelBashCommand.run(
      "printf out; printf err >&2; exit 7", in: directory, timeout: 5, output: output)
    #expect(result.firstLine == "exit 7")
    #expect(result.output == "outerr")
    #expect(result.answer == "exit 7\nouterr")
    var live = Data()
    var chunks = stream.makeAsyncIterator()
    while live.count < 6, let chunk = await chunks.next() { live.append(chunk) }
    #expect(String(decoding: live, as: UTF8.self) == "outerr")
  }

  @Test("the command starts in the Work folder")
  func startsInTheFolder() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "harmony-bash-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try Data("here".utf8).write(to: folder.appending(path: "marker.txt"))
    let result = try await TunnelBashCommand.run("cat marker.txt", in: folder, timeout: 5, output: { _ in })
    #expect(result.firstLine == "exit 0")
    #expect(result.output == "here")
  }

  @Test("the timeout stops the command and names itself in the result")
  func timeout() async throws {
    let result = try await TunnelBashCommand.run(
      "printf before; while :; do :; done", in: FileManager.default.temporaryDirectory, timeout: 1, output: { _ in })
    #expect(result.firstLine == "timed out after 1 seconds")
    #expect(result.output.hasPrefix("before"))
  }

  @Test("a timed-out shell does not wait for a child that inherited its output")
  func timeoutDoesNotWaitForOutputHolders() async throws {
    let clock = ContinuousClock()
    let start = clock.now
    let result = try await TunnelBashCommand.run(
      "sleep 3 & wait", in: FileManager.default.temporaryDirectory, timeout: 1, output: { _ in })
    #expect(result.firstLine == "timed out after 1 seconds")
    #expect(clock.now - start < .seconds(2))
  }

  @Test("output past the capture cap stops the command")
  func outputLimit() async throws {
    let result = try await TunnelBashCommand.run(
      "yes", in: FileManager.default.temporaryDirectory, timeout: 10, output: { _ in })
    #expect(result.firstLine == "output limit reached (262144 bytes); command stopped")
    #expect(result.output.utf8.count == TunnelBashCommand.maximumOutputBytes)
  }
}
#endif
