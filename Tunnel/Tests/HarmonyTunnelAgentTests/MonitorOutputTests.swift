#if os(macOS)
import Foundation
import HarmonyCore
import Logging
import Testing

@testable import HarmonyTunnelAgent

@Suite("Monitor output delivery")
struct MonitorOutputTests {
  private enum SendFailure: Error { case disconnected }

  private actor Receiver {
    var attempts: [TunnelCallProgress] = []

    func send(_ progress: TunnelCallProgress) throws {
      attempts.append(progress)
      if attempts.count == 1 { throw SendFailure.disconnected }
    }
  }

  @Test("a failed batch is retried unchanged before later lines")
  func retriesAndFlushes() async throws {
    let receiver = Receiver()
    let (events, sink) = AsyncStream.makeStream(of: TunnelCallRunner.LiveOutputEvent.self)
    sink.yield(.chunk(Data("first\n".utf8)))
    sink.yield(.tick)
    sink.yield(.chunk(Data("last".utf8)))
    sink.finish()

    try await TunnelCallRunner.streamLiveOutput(events, call: "job", monitor: true, logger: Logger(label: "test")) {
      try await receiver.send($0)
    }

    let attempts = await receiver.attempts
    #expect(attempts.count == 3)
    #expect(attempts[0] == attempts[1])
    #expect(attempts[0].sequence == 0)
    #expect(attempts[0].lines == ["first"])
    #expect(attempts[2].sequence == 1)
    #expect(attempts[2].lines == ["last"])
  }

  @Test("buffered output retains every line and its whitespace")
  func keepsBufferedLines() {
    var lines = MonitorLines()
    let input = Array(repeating: "  detail\r\n", count: 250).joined() + "\nlast"
    lines.append(Data(input.utf8))
    let finished = lines.finish()
    #expect(finished)
    let result = lines.takeCompleted()
    #expect(result.count == 252)
    #expect(result.first == "  detail")
    #expect(result.dropFirst(250).first == "")
    #expect(result.last == "last")
  }
}
#endif
