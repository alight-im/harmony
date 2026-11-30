/// The events a monitor script sends its conversation (docs/DATA.md,
/// Monitor scripts): the lines it prints, and its end.
enum MonitorEvents {
  /// What the computer answers for a script that failed or threw, before
  /// the reason.
  static let failurePrefix = "Failed:"

  /// The job a monitor's events name: its call's first 8 characters.
  static func job(_ record: TunnelCallRecord) -> String { String(record.call.prefix(8)) }

  /// Lines the monitor printed, waiting for the reply's next step.
  static func printed(_ lines: [String], by record: TunnelCallRecord, at: Int64, rows: HarmonyRows) async throws {
    let batch = record.monitorSequence.map { "sequence-\($0)" } ?? "time-\(at)"
    let event = ConversationEvent(
      event: "\(record.call):\(batch)", kind: .monitorOutput, source: job(record),
      text: "Monitor `\(job(record))` printed:\n" + lines.joined(separator: "\n"), at: at)
    try await ConversationEventDelivery.deliver(event, to: record.conversation, owner: record.owner, rows: rows)
  }

  /// The monitor ended on the computer: finished, threw, failed or hit its
  /// max time. `output` is its final output, or why it failed.
  static func ended(_ record: TunnelCallRecord, output: String, at: Int64, rows: HarmonyRows) async throws {
    let failed = output.hasPrefix(failurePrefix)
    let how = failed ? "failed" : "ended"
    let event = ConversationEvent(
      event: "\(record.call):end", kind: .monitorEnded, source: job(record),
      text: "Monitor `\(job(record))` \(how) after \(seconds(record, at: at)) seconds (max \(record.input.allowedSeconds)):\n"
        + (output.isEmpty ? "(no output)" : output),
      failed: failed ? true : nil, at: at)
    try await ConversationEventDelivery.deliver(event, to: record.conversation, owner: record.owner, rows: rows)
  }

  /// The monitor was stopped before it ended, by `who`.
  static func stopped(_ record: TunnelCallRecord, by who: String, at: Int64, rows: HarmonyRows) async throws {
    let output = record.output.map { TunnelCallRecord.clipped($0) } ?? ""
    let event = ConversationEvent(
      event: "\(record.call):end", kind: .monitorEnded, source: job(record),
      text: "Monitor `\(job(record))` was stopped by \(who) after \(seconds(record, at: at)) seconds. Output so far:\n"
        + (output.isEmpty ? "(none)" : output),
      at: at)
    try await ConversationEventDelivery.deliver(event, to: record.conversation, owner: record.owner, rows: rows)
  }

  private static func seconds(_ record: TunnelCallRecord, at: Int64) -> Int64 { max(0, at - record.created) / 1000 }
}
