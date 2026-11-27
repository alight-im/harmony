import Foundation
import HarmonyCore

extension TunnelCallRunner {
  /// Runs one bash-mode command in the call's Work folder, streaming its
  /// combined output as the call's live output, and answers the call's text
  /// (docs/BASH_MODE.md, The `bash` tool).
  func runCommand(_ command: String, timeout: Int64) async throws -> String {
    let (events, sink) = AsyncStream.makeStream(of: LiveOutputEvent.self)
    return try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { await streamLiveOutput(events) }
      group.addTask {
        while true {
          try await Task.sleep(for: Self.progressInterval)
          sink.yield(.tick)
        }
      }
      defer {
        sink.finish()
        group.cancelAll()
      }
      let result = try await TunnelBashCommand.run(command, in: folder, timeout: timeout) { sink.yield(.chunk($0)) }
      return result.answer
    }
  }
}
