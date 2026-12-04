import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Vertical tabs, profile-wide favorites and nested pinned folders.
struct LibrarySidebar: View {
  let space: BrowserEntry.Space
  @Environment(BrowserStore.self) private var browser
  @State private var editor: Editor?
  @State private var name = ""
  @State private var icon = "safari"

  private enum Editor: Identifiable, Equatable {
    case space, rename, profile, folder(String?)
    var id: String { title }
    var title: String {
      switch self {
      case .space: "New Space"
      case .rename: "Edit Space"
      case .profile: "New Profile"
      case .folder: "New Folder"
      }
    }
  }

  var body: some View {
    let tabs = browser.library.visible(in: space)
    List {
      Section {
        Menu {
          ForEach(browser.library.profiles.values.sorted { $0.name < $1.name }) { profile in
            Button {
              var changed = space
              changed.profile = profile.id
              browser.save(.space(changed))
            } label: {
              Label(profile.name, systemImage: profile.id == space.profile ? "checkmark" : "person")
            }
          }
          Button("New Profile", systemImage: "person.badge.plus") { edit(.profile) }
        } label: {
          Label(browser.library.profiles[space.profile]?.name ?? space.name, systemImage: "person.crop.circle")
        }
      }
      Section("Favorites") {
        ForEach(tabs) { tab in
          if case .favorite = tab.placement { TabRow(tab: tab, space: space) }
        }
      }
      Section("Pinned") {
        ForEach(children(nil)) { folder in folderRow(folder, ancestors: []) }
        ForEach(tabs) { tab in
          if case .pinned(_, nil) = tab.placement { TabRow(tab: tab, space: space) }
        }
      }
      Section("Tabs") {
        Button("New Tab", systemImage: "plus") { browser.open(in: space) }
          .keyboardShortcut("t")
        ForEach(tabs) { tab in
          if case .today = tab.placement { TabRow(tab: tab, space: space) }
        }
      }
      Section {
        Button("Archive", systemImage: "archivebox") { browser.open(BrowserAddress.archive, in: space) }
        Button("Settings", systemImage: "gearshape") { browser.open(BrowserAddress.settings, in: space) }
          .keyboardShortcut(",")
      }
    }
    .listStyle(.sidebar)
    .navigationTitle(space.name)
    .switchesSpaces(browser)
    .safeAreaBar(edge: .bottom) { SpaceSwitcher(browser: browser) }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu("Organize", systemImage: "ellipsis") {
          Button("New Space", systemImage: "plus") { edit(.space) }
          Button("Edit Space", systemImage: "pencil") { edit(.rename) }
          Button("New Folder", systemImage: "folder.badge.plus") { edit(.folder(nil)) }
          Button("Move Space Left", systemImage: "arrow.left") { move(-1) }
          Button("Move Space Right", systemImage: "arrow.right") { move(1) }
        }
      }
    }
    .sheet(item: $editor) { editing in
      NavigationStack {
        Form {
          TextField("Name", text: $name)
          if editing == .space || editing == .rename {
            Picker("Icon", selection: $icon) {
              ForEach(["safari", "briefcase", "book", "house", "star", "folder", "hammer"], id: \.self) { symbol in
                Image(systemName: symbol).tag(symbol)
              }
            }
          }
        }
        .navigationTitle(editing.title)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editor = nil } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { commit(editing) }.disabled(trimmed.isEmpty)
          }
        }
      }
    }
  }

  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func move(_ step: Int) {
    for changed in BrowserStripItem.space(space.id).reordered(in: browser.library, by: step) {
      browser.save(.space(changed))
    }
  }

  private func children(_ parent: String?) -> [BrowserEntry.Folder] {
    browser.library.folders.values.filter { $0.space == space.id && $0.parent == parent }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private func folderRow(_ folder: BrowserEntry.Folder, ancestors: Set<String>) -> AnyView {
    let path = ancestors.union([folder.id])
    return AnyView(DisclosureGroup {
      ForEach(children(folder.id).filter { !path.contains($0.id) }) { child in
        folderRow(child, ancestors: path)
      }
      ForEach(browser.library.visible(in: space)) { tab in
        if case .pinned(_, let parent) = tab.placement, parent == folder.id { TabRow(tab: tab, space: space) }
      }
      Button("New Folder", systemImage: "folder.badge.plus") { edit(.folder(folder.id)) }
    } label: { Label(folder.name, systemImage: "folder") })
  }

  private func edit(_ target: Editor) {
    name = ""
    icon = "safari"
    if case .rename = target { name = space.name; icon = space.icon }
    editor = target
  }

  private func commit(_ target: Editor) {
    switch target {
    case .space: browser.newSpace(name: trimmed, profile: space.profile, icon: icon)
    case .rename:
      var changed = space
      changed.name = trimmed
      changed.icon = icon
      browser.save(.space(changed))
    case .profile:
      let profile = BrowserEntry.Profile(id: browser.minter.id(), name: trimmed)
      browser.save(.profile(profile))
      var changed = space
      changed.profile = profile.id
      browser.save(.space(changed))
    case .folder(let parent):
      browser.save(.folder(.init(id: browser.minter.id(), space: space.id, parent: parent, name: trimmed)))
    }
    editor = nil
  }
}

/// One selectable tab shared by the sidebar and the horizontal strip.
struct TabRow: View {
  let tab: BrowserEntry.Tab
  let space: BrowserEntry.Space
  var compact = false
  @Environment(BrowserStore.self) private var browser

  var body: some View {
    let active = browser.current(space)?.id == tab.id
    HStack(spacing: 4) {
      Button { browser.select(tab, in: space) } label: {
        Label(tab.title, systemImage: BrowserAddress.internalPage(tab.url) ? "square" : "globe")
          .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }
      .accessibilityAddTraits(active ? .isSelected : [])
      if active || compact {
        Button("Close Tab", systemImage: "xmark") { browser.close(tab) }
          .labelStyle(.iconOnly)
          .frame(minWidth: 32, minHeight: 36)
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .background(active ? Color.primary.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
    .contextMenu {
      Button("Pin Tab", systemImage: "pin") { place(.pinned(space: space.id, folder: nil)) }
      Button("Add to Favorites", systemImage: "star") { place(.favorite(profile: space.profile)) }
      Button("Move to Today", systemImage: "clock") { place(.today(space: space.id)) }
      ForEach(browser.library.folders.values.filter { $0.space == space.id }.sorted { $0.name < $1.name }) { folder in
        Button(folder.name, systemImage: "folder") { place(.pinned(space: space.id, folder: folder.id)) }
      }
      Divider()
      Button("Close Tab", systemImage: "xmark") { browser.close(tab) }
    }
  }

  private func place(_ placement: BrowserEntry.Placement) {
    var updated = tab
    updated.placement = placement
    updated.active = browser.minter.now()
    browser.save(.tab(updated))
  }
}
