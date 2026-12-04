import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement
import HarmonyTunnelConfiguration

/// `harmony cloud …`: the account's Cloud computer, its own ACS sandbox, and
/// which computer new conversations work on (docs/apps CLI, Cloud).
struct CloudCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "cloud",
    abstract: "See, start, pause and delete your Cloud computer, and pick the computer new conversations use.",
    discussion: """
      Cloud is your own computer in Alight Cloud: new conversations work there until you pick one \
      of your machines with `harmony cloud use`, and the last pick stays this device's default.
      """,
    subcommands: [Status.self, Start.self, Pause.self, Delete.self, Use.self, Serve.self, Image.self]
  )

  struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "status", abstract: "Your Cloud's state, its tunnel and this device's default computer.")

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let (cloud, devices) = try await connection.resolve().connect {
        (try await $0.cloud().synced(), try await $0.tunnelDevices().synced())
      }
      let pick = try ComputerPick.stored()
      let picked = pick.device.map { id in devices.first { $0.device == id }?.name ?? id } ?? "Cloud"
      try output.print(cloud) {
        var lines = ["state: \(cloud.state.rawValue)" + (cloud.desired.map { " (asked: \($0.rawValue))" } ?? "")]
        if let sandbox = cloud.sandbox { lines.append("sandbox: \(sandbox)") }
        let tunnel = cloud.device.map { _ in cloud.isOnline(at: millisecondsNow()) ? "online" : "offline" } ?? "not registered"
        lines.append("tunnel: \(tunnel)")
        if let error = cloud.error { lines.append("error: \(error)") }
        lines.append("new conversations: \(picked)")
        return lines.joined(separator: "\n")
      }
    }
  }

  struct Start: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "start", abstract: "Make your Cloud on first use, or resume it when paused.")

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      try await connection.resolve().connect { try await $0.setCloud(.running) }
      Console.standard("Cloud is starting; `harmony cloud status` shows when its tunnel is online.")
    }
  }

  struct Pause: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "pause",
      abstract: "Pause your Cloud: it stops, keeping its folders, until the next tool call or start.")

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      try await connection.resolve().connect { try await $0.setCloud(.paused) }
      Console.standard("Cloud is pausing.")
    }
  }

  struct Delete: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "delete",
      abstract: "Delete your Cloud and everything in it; its logins serve nothing until you sign in again.")

    @Flag(help: "Confirm deleting the Cloud and its folders.")
    var yes = false

    @OptionGroup var connection: AccountConnectionOptions

    func validate() throws {
      guard yes else { throw ValidationError("deleting your Cloud removes its folders; pass --yes to confirm") }
    }

    func run() async throws {
      try await connection.resolve().connect { try await $0.setCloud(.deleted) }
      Console.standard("Cloud is being deleted.")
    }
  }

  struct Use: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "use",
      abstract: "Pick the computer new conversations from this device work on: `cloud` or one of your machines.")

    @Argument(help: "`cloud`, or a machine's id, machine id or name.")
    var computer: String

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      if computer.caseInsensitiveCompare("cloud") == .orderedSame {
        try ComputerPick(device: nil).save()
        Console.standard("new conversations work on Cloud")
        return
      }
      let reference = TunnelDeviceReference(text: computer)
      let device = try await connection.resolve().connect { try await reference.resolve(on: $0) }
      guard !device.isCloud else {
        try ComputerPick(device: nil).save()
        Console.standard("new conversations work on Cloud")
        return
      }
      try ComputerPick(device: device.device).save()
      Console.standard("new conversations work on \(device.name)")
    }
  }
}
