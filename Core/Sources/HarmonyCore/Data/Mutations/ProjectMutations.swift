import AlightPaperKit
import Foundation
import KwiftDB

/// `harmony-project-save` and `harmony-project-delete`.
enum ProjectMutations {
  static let save = MutationFunction(name: HarmonyMutationName.projectSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(ProjectSave.self, from: arguments)
    try Check.id(save.project, "project")
    guard !save.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("a project needs a title")
    }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(ProjectRecord.Key(owner: owner, project: save.project))
    let description = save.description.flatMap { $0.isEmpty ? nil : $0 }
    let record = ProjectRecord(
      owner: owner,
      project: save.project,
      title: save.title,
      description: description,
      archived: save.archived ? (existing?.archived ?? save.at) : nil,
      pinned: save.pinned.map { $0 ? (existing?.pinned ?? save.at) : nil } ?? existing?.pinned,
      created: existing?.created ?? save.at,
      updated: save.at
    )
    try await rows.save(record)
    return try Check.answer(record)
  }

  /// Deletes the project; what named it stays, in no project.
  static let delete = MutationFunction(name: HarmonyMutationName.projectDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ProjectTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    let named: [Condition] = [.equals("owner", owner), .equals("project", target.project)]
    for var conversation in try await rows.all(ConversationRecord.self, where: named) {
      conversation.project = nil
      try await rows.save(conversation)
    }
    for var artifact in try await rows.all(ArtifactRecord.self, where: named) {
      artifact.project = nil
      try await rows.save(artifact)
    }
    for var page in try await rows.all(PageRecord.self, where: named) {
      page.project = nil
      try await rows.save(page)
    }
    try await rows.remove(ProjectRecord.Key(owner: owner, project: target.project))
    return .bool(true)
  }
}
