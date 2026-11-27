import HarmonyCore

extension TunnelTools {
  /// Runs one bash-mode `command` on the computer as a `bash` tunnel call and
  /// answers the agent's result (docs/BASH_MODE.md, The `bash` tool).
  ///
  /// Unlike a script, the call never becomes a background job: this follows
  /// it until it ends, turning what each live-output update adds into
  /// `progress`. A stopped reply cancels the call, so the computer
  /// terminates the command.
  func runCommand(_ command: String, timeout: Int64, progress: AgentToolProgress) async throws -> String {
    let input = TunnelCallInput(tool: .bash, timeout: timeout, command: command)
    guard let call = try await start(input) else { return Self.offline }
    do {
      return try await followCommand(call, progress: progress)
    } catch {
      await cancel(call)
      throw error
    }
  }

  /// Polls `call` until it ends, reporting new live output as progress.
  /// Gives up, cancelling it, once its timeout plus ``grace`` has passed.
  private func followCommand(_ call: String, progress: AgentToolProgress) async throws -> String {
    var shown = ""
    while true {
      guard let current = try await find(call) else { return "The call is gone." }
      switch current.state {
      case .done:
        return current.output ?? ""
      case .cancelled:
        return "The call was cancelled."
      case .running:
        let live = current.output ?? ""
        let added = TunnelLiveOutput.added(from: shown, to: live)
        if !added.isEmpty { progress(added) }
        shown = live
      case .queued:
        break
      }
      if now() > current.created + (current.input.allowedSeconds + Self.grace) * 1000 {
        await cancel(call)
        return Self.lateAnswer
      }
      try await Task.sleep(for: Self.pollInterval)
    }
  }
}
