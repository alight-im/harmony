import Foundation
import KwiftDB

/// `harmony-work-folder-save` and `harmony-work-folder-delete`.
enum WorkFolderMutations {
  static let save = MutationFunction(name: HarmonyMutationName.workFolderSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(WorkFolderSave.self, from: arguments)
    try Check.id(save.folder, "folder")
    guard !save.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("a folder needs a path")
    }
    let record = WorkFolderRecord(owner: owner, folder: save.folder, path: save.path, device: save.device)
    try await HarmonyRows(run).save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.workFolderDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(WorkFolderTarget.self, from: arguments)
    try await HarmonyRows(run).remove(WorkFolderRecord.Key(owner: owner, folder: target.folder))
    return .bool(true)
  }
}
