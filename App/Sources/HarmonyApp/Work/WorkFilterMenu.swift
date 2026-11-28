import SwiftUI

/// The Work list's filter button and menu, in the manner of Photos: sort
/// on top, the state filter, then Machines, Folders, Types and View Options
/// submenus. The button fills while anything is left out.
struct WorkFilterMenu: View {
  @Binding var filter: WorkListFilter
  /// Every computer the list can show, Cloud included: its machine key
  /// (``WorkListFilter/machine(of:)``) and name.
  var machines: [(id: String, name: String)]
  /// Every folder the list can show (``WorkListFilter/folder(of:)``).
  var folders: [String]

  var body: some View {
    Menu {
      ControlGroup {
        ForEach(WorkListSort.allCases) { sort in
          Button {
            filter.sort = sort
          } label: {
            Label(sort.title, systemImage: filter.sort == sort ? "checkmark" : sort.systemImage)
          }
        }
      }
      Picker("Filter", selection: $filter.scope) {
        ForEach(WorkListScope.allCases) { scope in
          Label(scope.title, systemImage: scope.systemImage).tag(scope)
        }
      }
      .pickerStyle(.inline)
      Section {
        Menu {
          ForEach(machines, id: \.id) { machine in
            Toggle(machine.name, isOn: shown(machine.id, in: \.hiddenMachines))
          }
        } label: {
          Label("Machines", systemImage: "desktopcomputer")
        }
        Menu {
          ForEach(folders, id: \.self) { folder in
            Toggle(folderName(folder), isOn: shown(folder, in: \.hiddenFolders))
          }
        } label: {
          Label("Folders", systemImage: "folder")
        }
        Menu {
          ForEach(WorkConversationType.allCases) { type in
            Toggle(isOn: shown(type)) { Label(type.title, systemImage: type.systemImage) }
          }
        } label: {
          Label("Types", systemImage: "square.stack")
        }
        Menu {
          Toggle(isOn: $filter.showsArchived) { Label("Show Archived", systemImage: "archivebox") }
          Picker(selection: $filter.grouping) {
            ForEach(WorkListGrouping.allCases) { Text($0.title).tag($0) }
          } label: {
            Label("Group By", systemImage: "rectangle.3.group")
          }
          .pickerStyle(.menu)
          Toggle(isOn: $filter.compactRows) { Label("Compact Rows", systemImage: "list.dash") }
        } label: {
          Label("View Options", systemImage: "eye")
        }
      }
      if filter != WorkListFilter() {
        Button("Reset", systemImage: "arrow.counterclockwise") { filter = WorkListFilter() }
      }
    } label: {
      Label(
        "Filter",
        systemImage: filter.narrowsList ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
    }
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
