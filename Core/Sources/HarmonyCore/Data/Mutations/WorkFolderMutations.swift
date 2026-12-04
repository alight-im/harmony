import Foundation
import KwiftDB
import Logging

/// Saving, selecting and forgetting Work folders.
enum WorkFolderMutations {
  private static let logger = Logger(label: "harmony.work-folder")

  static let save = MutationFunction(name: HarmonyMutationName.workFolderSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(WorkFolderSave.self, from: arguments)
    try Check.id(save.folder, "folder")
    guard MountLifecycle.isAbsolute(save.path) else {
      logger.warning("refused a relative Work folder")
      throw FunctionFailure.refused("mount_folder_unavailable")
    }
    let record = WorkFolderRecord(owner: owner, folder: save.folder, path: save.path, device: save.device)
    try await HarmonyRows(run).save(record)
    return try Check.answer(record)
  }

  /// Only the leader sees the current conversation and folder registration.
  /// A fresh mount is still required, even if the replacement is a plain folder.
  static let repair = MutationFunction(name: HarmonyMutationName.workFolderRepair.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let choice = try Check.arguments(WorkFolderRepair.self, from: arguments)
    try Check.id(choice.conversation, "conversation")
    try Check.id(choice.folder, "folder")
    let rows = HarmonyRows(run)
    let key = ConversationRecord.Key(owner: owner, conversation: choice.conversation)
    guard var chat = try await rows.find(key) else { throw FunctionFailure.refused("no such conversation") }
    guard chat.canRepairMount, chat.device == choice.device, chat.folder?.utf8.elementsEqual(choice.source.utf8) == true,
      chat.updated == choice.revision
    else {
      logger.warning("refused repair of a changed mount")
      throw FunctionFailure.refused("mount_changed")
    }
    guard let folder = try await rows.find(WorkFolderRecord.Key(owner: owner, folder: choice.folder)),
      folder.device == chat.device, folder.path.utf8.elementsEqual(choice.path.utf8), MountLifecycle.isAbsolute(folder.path)
    else {
      logger.warning("refused repair with an unavailable Work folder")
      throw FunctionFailure.refused("mount_folder_unavailable")
    }

    chat.folder = folder.path
    chat.mount = ConversationMount(source: folder.path)
    chat.failure = "The mount failed. Retry with \(folder.path)."
    chat.updated = max(chat.updated, choice.at)
    try await rows.save(chat)
    return .bool(true)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.workFolderDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(WorkFolderTarget.self, from: arguments)
    try await HarmonyRows(run).remove(WorkFolderRecord.Key(owner: owner, folder: target.folder))
    return .bool(true)
  }
}
