import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony record`: starts and stops context export sessions on the server
/// (docs/DATA.md, Context export).
struct RecordCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "record",
    abstract: "Start and stop context export sessions.",
    discussion: """
      While recording, every model request one of the account's replies makes is written out as \
      Markdown on the server. Needs the context_export entitlement. The server is reached over sync, \
      like the apps: pass --host/--port/--token, set HARMONY_HOST, HARMONY_SYNC_PORT and \
      HARMONY_ACCOUNT_TOKEN, or sign in as this computer's tunnel agent with neither.
      """,
    subcommands: [RecordStartCommand.self, RecordStopCommand.self]
  )
}

struct RecordStartCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "start", abstract: "Start recording model requests.")

  @OptionGroup var options: AccountConnectionOptions

  func run() async throws {
    let session = try await options.resolve().connect { connection in
      try await connection.startRecording()
    }
    print("recording session \(session)")
  }
}

struct RecordStopCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "stop", abstract: "Stop recording model requests.")

  @OptionGroup var options: AccountConnectionOptions

  func run() async throws {
    try await options.resolve().connect { connection in
      try await connection.stopRecording()
    }
    print("recording stopped")
  }
}
