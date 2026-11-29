import SwiftUI

/// The Work list's filter button and menu, in the manner of Photos: the
/// state filter, then Machines, Folders, Types and View Options
/// submenus. The button fills while anything is left out.
///
/// It redraws only when what it shows changes (``==``): a conversation
/// updating in the list behind an open menu would otherwise rebuild it,
/// and the system closes a menu rebuilt while open.
struct WorkFilterMenu: View, Equatable {
  /// One computer the list can show.
  struct Machine: Hashable {
    /// Its machine key (``WorkListFilter/machine(of:)``).
    var id: String
    var name: String
  }

  @Binding var filter: WorkListFilter
  var machines: [Machine]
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
          toggle("Show Settled", systemImage: "checkmark.circle", isOn: $filter.showsArchived)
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
      // Only when there is something to reset: a native menu leaves out an
      // action that cannot apply rather than showing it disabled.
      if filter != WorkListFilter() {
        Section {
          Button("Reset", systemImage: "arrow.counterclockwise") { filter = WorkListFilter() }
            .keepsMenuOpen()
        }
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
    .keepsMenuOpen()
  }

  /// An item turned on and off, with a checkmark while on.
  private func toggle(_ title: String, systemImage: String? = nil, isOn: Binding<Bool>) -> some View {
    choice(title, systemImage: systemImage, isOn: isOn.wrappedValue) { isOn.wrappedValue.toggle() }
  }

  nonisolated static func == (left: Self, right: Self) -> Bool {
    MainActor.assumeIsolated {
      left.filter == right.filter && left.machines == right.machines && left.folders == right.folders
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

extension View {
  /// Keeps the menu open after this item is picked, so several filters can
  /// be set in one go (iOS and iPadOS; macOS has no such behavior and
  /// closes its menus as usual).
  @ViewBuilder fileprivate func keepsMenuOpen() -> some View {
    #if os(macOS)
      self
    #else
      menuActionDismissBehavior(.disabled)
    #endif
  }
}
