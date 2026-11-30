import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

extension WorkCommand {
  /// `harmony work jobs <conv>`: a conversation's background scripts and
  /// monitors, as its Tasks sheet lists them (docs/DATA.md, Background jobs;
  /// Monitor scripts).
  struct Jobs: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "jobs", abstract: "List a conversation's background scripts and monitors, newest first.")

    @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
    var conversation: String

    @Flag(help: "Only the ones still running.")
    var running = false

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let reference = ConversationReference(text: conversation)
      let onlyRunning = running
      let jobs = try await connection.resolve().connect { connection in
        let record = try await reference.resolve(on: connection)
        return try await connection.tunnelJobs(record.conversation).synced()
          .filter { !onlyRunning || $0.state == .queued || $0.state == .running }
      }
      let now = millisecondsNow()
      try output.print(jobs) {
        guard !jobs.isEmpty else { return "(no jobs)" }
        return jobs.map { job in
          let kind = job.isMonitor ? "monitor" : "script"
          let elapsed = max(0, (job.state == .queued || job.state == .running ? now : job.updated) - job.created) / 1000
          let limit = job.isMonitor ? " of \(job.input.allowedSeconds)s" : ""
          let firstLine = job.input.script?.split(separator: "\n").first.map(String.init) ?? ""
          return "\(job.call.prefix(8))  \(kind)  \(job.state.rawValue)  \(elapsed)s\(limit)  \(firstLine)"
        }.joined(separator: "\n")
      }
    }
  }

  /// `harmony work stop <job>`: stops a background script or monitor, as the
  /// Tasks sheet's stop button does (`harmony-tunnel-job-stop`).
  struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "stop", abstract: "Stop a background script or monitor by its job id (8 characters or more).")

    @Argument(help: "The job: the start of its call's id, as `harmony work jobs` shows it.")
    var job: String

    @OptionGroup var connection: AccountConnectionOptions
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let wanted = job.lowercased()
      let (call, stopped) = try await connection.resolve().connect { connection in
        guard let record = try await connection.tunnelJob(wanted).synced() else { throw ValidationError("no job \(wanted)") }
        let running = record.state == .queued || record.state == .running
        if running { try await connection.stopTunnelJob(TunnelJobStop(call: record.call, at: millisecondsNow())) }
        return (record.call, running)
      }
      try output.print(["job": call, "stopped": "\(stopped)"]) {
        stopped ? "stopped \(call.prefix(8))" : "\(call.prefix(8)) had already ended"
      }
    }
  }
}
