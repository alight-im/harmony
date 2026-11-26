extension ProcessRunner {
  /// Runs `command`, echoing each output line to `console`, and throws when
  /// it exits non-zero.
  public static func stream(_ command: Command, to console: Console) async throws {
    let status = try await run(command) { console($0) }
    guard status == 0 else { throw ToolError.commandFailed(command: command.display, status: status) }
  }
}
