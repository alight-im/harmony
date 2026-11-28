import SwiftUI

/// The Work list's ``WorkListFilter``, kept on this device.
///
/// Each part is its own `AppStorage` value; sets are stored as their
/// members one per line. The review switch keeps the key it had before the
/// filter menu, so the choice carries over.
struct WorkListPreferences: DynamicProperty {
  @AppStorage("work.list.sort") private var sort = WorkListSort.recentActivity
  @AppStorage("work.list.scope") private var scope = WorkListScope.all
  @AppStorage("work.list.hiddenMachines") private var hiddenMachines = ""
  @AppStorage("work.list.hiddenFolders") private var hiddenFolders = ""
  @AppStorage("work.list.showsWork") private var showsWork = true
  @AppStorage("work.showsReviewSessions") private var showsReviews = false
  @AppStorage("work.list.showsSwitched") private var showsSwitched = true
  @AppStorage("work.list.showsArchived") private var showsArchived = false
  @AppStorage("work.list.grouping") private var grouping = WorkListGrouping.none
  @AppStorage("work.list.compactRows") private var compactRows = false

  var filter: WorkListFilter {
    get {
      var types: Set<WorkConversationType> = []
      if showsWork { types.insert(.work) }
      if showsReviews { types.insert(.review) }
      if showsSwitched { types.insert(.switchedFromChat) }
      return WorkListFilter(
        sort: sort, scope: scope, hiddenMachines: Self.set(hiddenMachines),
        hiddenFolders: Self.set(hiddenFolders), shownTypes: types, showsArchived: showsArchived,
        grouping: grouping, compactRows: compactRows)
    }
    nonmutating set {
      sort = newValue.sort
      scope = newValue.scope
      hiddenMachines = Self.text(newValue.hiddenMachines)
      hiddenFolders = Self.text(newValue.hiddenFolders)
      showsWork = newValue.shownTypes.contains(.work)
      showsReviews = newValue.shownTypes.contains(.review)
      showsSwitched = newValue.shownTypes.contains(.switchedFromChat)
      showsArchived = newValue.showsArchived
      grouping = newValue.grouping
      compactRows = newValue.compactRows
    }
  }

  var binding: Binding<WorkListFilter> {
    Binding(get: { filter }, set: { filter = $0 })
  }

  private static func set(_ text: String) -> Set<String> {
    Set(text.split(separator: "\n").map(String.init))
  }

  private static func text(_ set: Set<String>) -> String {
    set.sorted().joined(separator: "\n")
  }
}
