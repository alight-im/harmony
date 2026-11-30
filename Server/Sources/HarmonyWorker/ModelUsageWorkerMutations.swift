import HarmonyCore
import KwiftDB

/// The worker's model usage mutations (docs/USAGE.md).
enum ModelUsageWorkerMutations {
  /// The most rows one prune removes; the next hourly prune takes the rest.
  static let pruneLimit = 5_000

  /// Writes one request's row; a retried call writes the same row again.
  static func record(_ rows: HarmonyRows, _ record: ModelUsageRecord) async throws {
    try await rows.save(record)
  }

  /// Removes rows of requests that started before `prune.before`.
  static func prune(_ rows: HarmonyRows, _ prune: ModelUsagePrune) async throws {
    let old = try await rows.all(
      ModelUsageRecord.self,
      where: [.compare(Comparison(column: "at", relation: .less, value: .number(Number(prune.before))))],
      limit: pruneLimit)
    for record in old { try await rows.remove(record.key) }
  }
}
