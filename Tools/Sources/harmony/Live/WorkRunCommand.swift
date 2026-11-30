import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony work run --device <d> --folder <f> --script <file>`: runs a Swift
/// script through that computer's tunnel the way a Work reply's
/// `run_script` does, and prints its output (docs/CLI.md, Live debugging).
struct WorkCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "work",
    abstract: "Run Work scripts on a computer.",
    subcommands: [Run.self, Jobs.self, Stop.self, SyncPreference.self]
  )

  struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "run",
      abstract: "Run a Swift script in a Work folder through a computer's tunnel; print its output.",
      discussion: "The script runs in the HSR sandbox with the folder as its only filesystem, like a Work reply's run_script."
    )

    @Option(help: "The computer: its id, machine id or name; the folder's only computer without one.")
    var device: String?

    @Option(help: "The Work folder's path on that computer.")
    var folder: String

    @Option(help: "The Swift script's file; - reads standard input.")
    var script: String

    @Option(help: "Seconds the script may run (default 600, at most 1800).")
    var timeout: Int64?

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let source: String
      if script == "-" {
        source = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
      } else {
        source = try String(contentsOf: URL(filePath: script), encoding: .utf8)
      }
      let device = device.map(TunnelDeviceReference.init(text:))
      let folder = folder
      let timeout = timeout
      let record = try await connection.resolve().connect(timeout: nil) { connection in
        let computer = try await WorkFolderPlace.device(for: folder, named: device, on: connection)
        let call = UUID().uuidString.lowercased()
        try await connection.runScript(TunnelScriptRun(
          call: call, device: computer, folder: folder, script: source, timeout: timeout, at: millisecondsNow()))
        return try await connection.endedCall(call)
      }
      try output.print(record) { record.output ?? "(no output)" }
      if record.state == .cancelled { throw ExitCode(1) }
    }
  }
}
