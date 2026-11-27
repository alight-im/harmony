import HarmonyCore

/// Arguments of `harmony-page-write`: `save` for `owner`.
struct PageWrite: Codable, Sendable {
  var owner: String
  var save: PageSave
}

/// Arguments of `harmony-page-remove`: `target` for `owner`.
struct PageRemove: Codable, Sendable {
  var owner: String
  var target: PageTarget
}

/// The worker's page writes, for chat tools (docs/PAGES.md, Operations):
/// the same ``PageWrites`` the apps' mutations use, for an owner the worker
/// names.
enum PageWorkerMutations {
  static func write(_ rows: HarmonyRows, _ write: PageWrite) async throws -> PageRecord {
    try await PageWrites.save(write.save, owner: write.owner, rows: rows)
  }

  static func remove(_ rows: HarmonyRows, _ remove: PageRemove) async throws -> Bool {
    try await PageWrites.delete(remove.target, owner: remove.owner, rows: rows) != nil
  }
}
