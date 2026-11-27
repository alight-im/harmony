import Testing

@testable import HarmonyWorker

/// What a running call's live output gained between two reads, also once the
/// row's window moved on (docs/BASH_MODE.md).
@Suite("Tunnel live output")
struct TunnelLiveOutputTests {
  @Test("growing output adds its new end")
  func growing() {
    #expect(TunnelLiveOutput.added(from: "", to: "a\n") == "a\n")
    #expect(TunnelLiveOutput.added(from: "a\n", to: "a\nb\n") == "b\n")
    #expect(TunnelLiveOutput.added(from: "a\n", to: "a\n").isEmpty)
  }

  @Test("a moved window adds what follows the end already shown")
  func movedWindow() {
    let shown = (0..<400).map { "line \($0)\n" }.joined()
    let live = String((shown + "new 1\nnew 2\n").dropFirst(1_000))
    #expect(TunnelLiveOutput.added(from: shown, to: live) == "new 1\nnew 2\n")
  }

  @Test("output that came and left between reads is marked")
  func skipped() {
    #expect(TunnelLiveOutput.added(from: "old output", to: "all new") == TunnelLiveOutput.skipped + "all new")
  }
}
