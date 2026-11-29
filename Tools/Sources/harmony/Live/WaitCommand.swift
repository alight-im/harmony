import Foundation
import ArgumentParser
import HarmonyClient
import HarmonyCore

/// `harmony wait reply|call`: waits for a conversation's reply or a tunnel
/// call to end (docs/CLI.md, Waiting and autonomy). Exit codes: 0 done,
/// 1 failed, 2 timed out, 3 not signed in.
struct WaitCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "wait",
    abstract: "Wait for a reply or a tunnel call to end.",
    subcommands: [Reply.self, Call.self]
  )

  /// `--timeout`: default 10 minutes, at most an hour.
  struct Limit: ParsableArguments {
    @Option(help: "Seconds to wait (default 600, at most 3600).")
    var timeout = 600

    func validate() throws {
      guard (1...3600).contains(timeout) else { throw ValidationError("--timeout is 1 to 3600 seconds") }
    }
  }

  struct Reply: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "reply",
      abstract: "Wait until a conversation is idle; print its newest reply."
    )

    @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
    var conversation: String

    @OptionGroup var limit: Limit
    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let reference = ConversationReference(text: conversation)
      let server = try signedIn(connection)
      let ended = try await waiting(limit, on: server.host) {
        try await server.connect(timeout: nil) { connection in
          let record = try await reference.resolve(on: connection)
          var row: ConversationRecord?
          var messages: [MessageRecord] = []
          return try await watchConversation(record.conversation, on: connection) { change -> ConversationTranscript? in
            switch change {
            case .conversation(let next): row = next
            case .messages(let next): messages = next
            case .failed(let error): throw error
            }
            guard let row, row.runState == .idle, !messages.isEmpty else { return nil }
            return ConversationTranscript(conversation: row, messages: messages, allBranches: false)
          }
        }
      }
      let reply = ended.messages.last
      try output.print(reply) { reply?.transcriptText ?? "(no messages)" }
      if let reply, reply.state == .failed || reply.state == .cancelled { throw ExitCode(1) }
      if reply == nil, ended.conversation.failure != nil { throw ExitCode(1) }
    }
  }

  struct Call: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "call",
      abstract: "Wait until a tunnel call is done or cancelled; print it."
    )

    @Argument(help: "The call's id.")
    var call: String

    @OptionGroup var limit: Limit
    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let call = call
      let server = try signedIn(connection)
      let record = try await waiting(limit, on: server.host) {
        try await server.connect(timeout: nil) { try await $0.endedCall(call) }
      }
      try output.print(record) { record.transcriptText }
      if record.state == .cancelled { throw ExitCode(1) }
    }
  }
}

/// The server to sign in to, or exit code 3 when there is no way to sign in.
private func signedIn(_ options: AccountConnectionOptions) throws -> AccountServer {
  do { return try options.resolve() } catch let failure as AccountFailure {
    print("error: \(failure.localizedDescription)")
    throw ExitCode(3)
  }
}

/// Runs `body` for at most the limit's seconds; exit code 2 when it runs out.
private func waiting<Answer: Sendable>(
  _ limit: WaitCommand.Limit, on host: String, _ body: @escaping @Sendable () async throws -> Answer
) async throws -> Answer {
  let seconds = limit.timeout
  return try await withThrowingTaskGroup(of: Answer?.self) { group in
    group.addTask { try await body() }
    group.addTask {
      try await Task.sleep(for: .seconds(seconds))
      return nil
    }
    defer { group.cancelAll() }
    guard let first = try await group.next(), let answer = first else {
      print("error: still not done after \(seconds) seconds")
      throw ExitCode(2)
    }
    return answer
  }
}

extension HarmonyConnection {
  /// The tunnel call once it is done or cancelled.
  nonisolated func endedCall(_ call: String) async throws -> TunnelCallRecord {
    for try await record in tunnelCall(call).values {
      if let record, record.state.isFinal { return record }
    }
    throw CancellationError()
  }
}
