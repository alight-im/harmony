import HarmonyCore

/// Turns the V1 `work.folders` setting into `work_folders` rows.
enum WorkFolderMapper {
  /// An empty `device` (the server itself) becomes nil. Entries without an id are returned in `skipped` (their position).
  static func map(owner: String, settings: LegacySettings, consumed: inout Set<String>) -> (records: [WorkFolderRecord], skipped: [Int]) {
    guard let list = settings["work.folders"] else { return ([], []) }
    consumed.insert("work.folders")
    var records: [WorkFolderRecord] = []
    var skipped: [Int] = []
    for (position, item) in list.items.enumerated() {
      let id = item.text("id")
      guard !id.isEmpty else {
        skipped.append(position)
        continue
      }
      let device = item.text("device")
      records.append(WorkFolderRecord(owner: owner, folder: id, path: item.text("path"), device: device.isEmpty ? nil : device))
    }
    return (records, skipped)
  }
}
