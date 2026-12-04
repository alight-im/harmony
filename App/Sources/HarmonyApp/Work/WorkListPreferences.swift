import SwiftUI

/// The Work list's ``WorkListFilter``, kept on this device.
///
/// Display choices belong to the device. Hidden computers and folders
/// belong to the account that selected them.
@MainActor
struct WorkListPreferences: DynamicProperty {
  @Environment(AppModel.self) private var app
  @AppStorage("work.list.scope") private var scope = WorkListScope.all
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
        scope: scope, hiddenMachines: app.workLocations.hiddenMachines,
        hiddenFolders: app.workLocations.hiddenFolders, shownTypes: types, showsArchived: showsArchived,
        grouping: grouping, compactRows: compactRows)
    }
    nonmutating set {
      scope = newValue.scope
      app.workLocations.hiddenMachines = newValue.hiddenMachines
      app.workLocations.hiddenFolders = newValue.hiddenFolders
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
}
