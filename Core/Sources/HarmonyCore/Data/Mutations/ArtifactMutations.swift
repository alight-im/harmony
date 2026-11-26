import Foundation
import KwiftDB

/// `harmony-artifact-save` and `harmony-artifact-delete`.
enum ArtifactMutations {
  static let save = MutationFunction(name: HarmonyMutationName.artifactSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(ArtifactSave.self, from: arguments)
    try Check.id(save.artifact, "artifact")
    guard save.content.count <= Check.maximumText else { throw FunctionFailure.refused("artifact too long") }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(ArtifactRecord.Key(owner: owner, artifact: save.artifact))
    let record = ArtifactRecord(
      owner: owner, artifact: save.artifact, type: save.type, title: save.title, language: save.language,
      content: save.content, conversation: save.conversation, message: save.message,
      project: try await rows.project(save.project, owner: owner),
      created: existing?.created ?? save.at, updated: save.at
    )
    try await rows.save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.artifactDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ArtifactTarget.self, from: arguments)
    try await HarmonyRows(run).remove(ArtifactRecord.Key(owner: owner, artifact: target.artifact))
    return .bool(true)
  }
}
