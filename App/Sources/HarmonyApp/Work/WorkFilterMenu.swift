import SwiftUI

/// The Work list's filter button and menu, in the manner of Photos: the
/// state filter, then Machines, Folders, Types and View Options
/// submenus. The button fills while anything is left out.
struct WorkFilterMenu: View {
  @Binding var filter: WorkListFilter
  /// Every computer the list can show: its machine key
  /// (``WorkListFilter/machine(of:)``) and name.
  var machines: [(id: String, name: String)]
  /// Every folder the list can show (``WorkListFilter/folder(of:)``).
  var folders: [String]

  var body: some View {
    Menu {
      Section("Filter") {
        ForEach(WorkListScope.allCases) { scope in
          choice(scope.title, systemImage: scope.systemImage, isOn: filter.scope == scope) {
            filter.scope = scope
          }
        }
      }
      Section {
        Menu {
          ForEach(machines, id: \.id) { machine in
            toggle(machine.name, isOn: shown(machine.id, in: \.hiddenMachines))
          }
        } label: {
          Label("Machines", systemImage: "desktopcomputer")
        }
        Menu {
          ForEach(folders, id: \.self) { folder in
            toggle(folderName(folder), isOn: shown(folder, in: \.hiddenFolders))
          }
        } label: {
          Label("Folders", systemImage: "folder")
        }
        Menu {
          ForEach(WorkConversationType.allCases) { type in
            toggle(type.title, systemImage: type.systemImage, isOn: shown(type))
          }
        } label: {
          Label("Types", systemImage: "square.stack")
        }
        Menu {
          toggle("Show Archived", systemImage: "archivebox", isOn: $filter.showsArchived)
          toggle("Compact Rows", systemImage: "list.dash", isOn: $filter.compactRows)
          Section("Group By") {
            ForEach(WorkListGrouping.allCases) { grouping in
              choice(grouping.title, isOn: filter.grouping == grouping) { filter.grouping = grouping }
            }
          }
        } label: {
          Label("View Options", systemImage: "eye")
        }
      }
      // Always there, so the menu keeps its shape while choices change.
      Section {
        Button("Reset", systemImage: "arrow.counterclockwise") { filter = WorkListFilter() }
          .disabled(filter == WorkListFilter())
          .menuActionDismissBehavior(.disabled)
      }
    } label: {
      Label(
        "Filter",
        systemImage: filter.narrowsList ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
    }
  }

  /// One choice of several: a checkmark on the chosen one. Like every item
  /// here it leaves the menu open, as Photos' filter does; tapping outside
  /// closes it.
  private func choice(
    _ title: String, systemImage: String? = nil, isOn: Bool, select: @escaping () -> Void
  ) -> some View {
    Button(action: select) {
      if isOn {
        Label(title, systemImage: "checkmark")
      } else if let systemImage {
        Label(title, systemImage: systemImage)
      } else {
        Text(title)
      }
    }
    .menuActionDismissBehavior(.disabled)
  }

  /// An item turned on and off, with a checkmark while on.
  private func toggle(_ title: String, systemImage: String? = nil, isOn: Binding<Bool>) -> some View {
    choice(title, systemImage: systemImage, isOn: isOn.wrappedValue) { isOn.wrappedValue.toggle() }
  }

  /// On while `key` is not in the hidden set at `path`.
  private func shown(_ key: String, in path: WritableKeyPath<WorkListFilter, Set<String>>) -> Binding<Bool> {
    Binding(
      get: { !filter[keyPath: path].contains(key) },
      set: { isShown in
        if isShown { filter[keyPath: path].remove(key) } else { filter[keyPath: path].insert(key) }
      })
  }

  private func shown(_ type: WorkConversationType) -> Binding<Bool> {
    Binding(
      get: { filter.shownTypes.contains(type) },
      set: { isShown in
        if isShown { filter.shownTypes.insert(type) } else { filter.shownTypes.remove(type) }
      })
  }

  private func folderName(_ folder: String) -> String {
    folder.isEmpty ? "No Folder" : (folder as NSString).lastPathComponent
  }
}
