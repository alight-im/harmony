import Foundation
import ArgumentParser
import HarmonyClient
import HarmonyCore

/// `harmony get tunnel devices|calls`: the account's tunnel computers and
/// their calls.
struct GetTunnelCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "tunnel",
    abstract: "List tunnel computers and their calls.",
    subcommands: [Devices.self, Calls.self]
  )

  struct Devices: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "devices", abstract: "List the tunnel computers.")

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let devices = try await connection.resolve().connect { try await $0.tunnelDevices().synced() }
      let now = millisecondsNow()
      try output.print(devices) { devices.map { $0.summaryLine(at: now) }.joined(separator: "\n") }
    }
  }

  struct Calls: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "calls",
      abstract: "List tunnel calls.",
      discussion: """
        Without --conversation: the calls that are not done, on one computer or all. With \
        --conversation: that conversation's script calls, done ones included, newest first.
        """
    )

    @Option(help: "Only this computer: its id, machine id or name.")
    var device: String?

    @Option(help: "A conversation's script calls instead: an id, the start of one, or a title fragment.")
    var conversation: String?

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let device = device.map(TunnelDeviceReference.init(text:))
      let conversation = conversation.map(ConversationReference.init(text:))
      let calls = try await connection.resolve().connect { connection in
        if let conversation {
          let record = try await conversation.resolve(on: connection)
          let jobs = try await connection.tunnelJobs(record.conversation).synced()
          guard let device else { return jobs }
          let chosen = try await device.resolve(on: connection)
          return jobs.filter { $0.device == chosen.device }
        }
        let devices = if let device {
          [try await device.resolve(on: connection)]
        } else {
          try await connection.tunnelDevices().synced()
        }
        var calls: [TunnelCallRecord] = []
        for device in devices {
          calls += try await connection.tunnelCalls(device.device).synced()
        }
        return calls
      }
      try output.print(calls) { calls.map(\.transcriptText).joined(separator: "\n\n") }
    }
  }
}
