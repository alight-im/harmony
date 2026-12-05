import AlightPaperKit
import Foundation
import KwiftDB

/// `harmony-page-save` and `harmony-page-delete` (docs/PAGES.md, Operations).
enum PageMutations {
  static let save = MutationFunction(name: HarmonyMutationName.pageSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(PageSave.self, from: arguments)
    return try Check.answer(try await PageWrites.save(save, owner: owner, rows: HarmonyRows(run)))
  }

  static let delete = MutationFunction(name: HarmonyMutationName.pageDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(PageTarget.self, from: arguments)
    try await PageWrites.delete(target, owner: owner, rows: HarmonyRows(run))
    return .bool(true)
  }
}
