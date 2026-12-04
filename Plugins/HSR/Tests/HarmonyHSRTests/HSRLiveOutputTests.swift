#if os(macOS) || os(Linux)
import Foundation
import Synchronization
import Testing

@testable import HarmonyHSR

@Suite("A run's live output")
struct HSRLiveOutputTests {
  /// What a listener heard.
  private final class Heard: Sendable {
    private let bytes = Mutex(Data())
    var text: String { bytes.withLock { String(decoding: $0, as: UTF8.self) } }
    func add(_ chunk: Data) { bytes.withLock { $0.append(chunk) } }
  }

  @Test("a program's output is heard unless it is only data for its plugin")
  func programs() throws {
    let heard = Heard()
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 10, liveOutput: { heard.add($0) })
    let data = try router.run(
      HSRProcessRequest(executable: "echo", arguments: ["an answer"], showsOutput: false), for: "aws")
    #expect(data.output == "an answer\n")
    #expect(heard.text.isEmpty)

    let build = try router.run(HSRProcessRequest(executable: "echo", arguments: ["a build line"]), for: "demo")
    #expect(build.output == "a build line\n")
    #expect(heard.text == "a build line\n")
  }

  @Test("a short line is heard while the script still runs", .timeLimit(.minutes(1)))
  func shortLines() async throws {
    let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
    let capture = HSRWasmOutputCapture(pipe: Pipe(), limit: 1_024, live: { continuation.yield($0) })
    let reader = Task.detached { capture.readToEnd() }
    try capture.writer.write(contentsOf: Data("first line\n".utf8))
    // The writer is still open: this arrives only when the reader does not wait for more.
    var iterator = chunks.makeAsyncIterator()
    #expect(await iterator.next() == Data("first line\n".utf8))
    try capture.closeWriter()
    #expect(await reader.value == "first line\n")
  }

  /// The call goes to another machine whose answer waits for the line, so
  /// the line can only be heard while the call runs.
  @Test("what a script printed before a long call is heard during the call")
  func linesBeforeACall() async throws {
    let heard = Heard()
    let heardDuringCall = Mutex(false)
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 60,
      relay: { _, _ in
        let deadline = ContinuousClock.now + .seconds(5)
        while !heard.text.contains("before the call"), ContinuousClock.now < deadline {
          Thread.sleep(forTimeInterval: 0.02)
        }
        heardDuringCall.withLock { $0 = heard.text.contains("before the call") }
        return try HSRWire.encode(HSRHostResponse.success("answer"))
      },
      localMachine: "here", liveOutput: { heard.add($0) }, shows: { _ in })
    let script = """
      Show("before the call")
      Show(try HSRRemoteCall.call(
        plugin: "demo", operation: "slow", request: "", on: "elsewhere", as: String.self))
      """
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let output = try await HSRWasmModule(bytes: bytes).runWASI(in: .temporaryDirectory, capabilities: router)
    #expect(output == "before the call\nanswer\n")
    #expect(heardDuringCall.withLock { $0 })
  }
}
#endif
