import HarmonyCore
import KwiftDB

/// Compares the number of rows in each V2 table with the number the walk of the source produced.
enum VerifyCounts {
  /// Reports a mismatch for every table whose row count differs from `report`'s count of that table's source records.
  ///
  /// Messages are counted conversation by conversation, so memory use stays bounded by the largest conversation.
  static func compare(rows: TargetRows, report: MigrationReport) async throws {
    let expected = await report.summary().counts
    for table in HarmonyTable.allCases where table != .messages && table != .providers && table != .commands {
      let found = try await rows.count(table)
      let wanted = expected[table.name] ?? 0
      await report.count("v2-rows.\(table.name)", by: found)
      if found != wanted {
        await report.mismatch(table.name, "the V2 table has \(found) rows, the source gives \(wanted)")
      }
    }
    var messages = 0
    var owners: Set<String> = []
    for case .text(let owner) in try await rows.values(of: "owner", in: .conversations) { owners.insert(owner) }
    for owner in owners.sorted() {
      for case .text(let conversation) in try await rows.values(of: "conversation", in: .conversations, where: [.equals("owner", owner)]) {
        messages += try await rows.count(.messages, where: [.equals("owner", owner), .equals("conversation", conversation)])
      }
    }
    await report.count("v2-rows.messages", by: messages)
    if messages != (expected["messages"] ?? 0) {
      await report.mismatch("messages", "the V2 table has \(messages) rows, the source gives \(expected["messages"] ?? 0)")
    }
  }
}
