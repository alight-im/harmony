import Foundation
import KwiftDB

/// `harmony-page-save` and `harmony-page-delete`.
enum PageMutations {
  static let save = MutationFunction(name: HarmonyMutationName.pageSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(PageSave.self, from: arguments)
    try Check.id(save.page, "page")
    guard !save.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("a page needs a title")
    }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(PageRecord.Key(owner: owner, page: save.page))
    let record = PageRecord(
      owner: owner, page: save.page, parent: save.parent, title: save.title,
      icon: save.icon, section: save.section, blocks: save.blocks, order: save.order,
      project: try await rows.project(save.project, owner: owner),
      created: existing?.created ?? save.at, updated: save.at
    )
    try await rows.save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.pageDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PageTarget.self, from: arguments)
    try await HarmonyRows(run).remove(PageRecord.Key(owner: owner, page: target.page))
    return .bool(true)
  }
}
