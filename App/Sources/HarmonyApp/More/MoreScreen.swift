import AlightUIOutsiderUI
import HarmonyCore
import SwiftUI

/// The touch More tab: a two-column grid of the secondary surfaces, drawn as
/// quiet floating cards rather than another settings-style list.
struct MoreScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.presentFromShell) private var presentFromShell

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var cardZoom
  @State private var stack: [Step] = []
  @State private var editing: [String]?
  @State private var hidden = Set<String>()
  #if os(iOS)
    @State private var zoomSources = MoreZoomSources()
  #endif

  private enum Item: Identifiable, Hashable {
    case page(MoreDestination)
    case plugin(Plugin)

    var title: String {
      switch self {
      case .page(let value): value.title
      case .plugin(let plugin): plugin.name
      }
    }

    var symbol: String {
      if case .page(let value) = self { return value.symbol }
      return "app"
    }

    var color: Color {
      if case .page(let value) = self { return value.color }
      return .primary
    }

    var icon: PluginIcon? {
      if case .plugin(let plugin) = self { return plugin.icon }
      return nil
    }

    var id: String {
      switch self {
      case .page(let value): value.rawValue
      case .plugin(let plugin): "app/" + plugin.id
      }
    }
  }

  private var shortcuts: [Item] {
    let builtins = MoreDestination.ordered("").map(Item.page)
    let installed = app.apps.installedPlugins.filter { $0.isEnabled && $0.hasUI }.map(Item.plugin)
    let all = builtins + installed
    var remaining = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    let ordered = (editing ?? app.moreOrder).compactMap { remaining.removeValue(forKey: $0) }
    return ordered + all.filter { remaining[$0.id] != nil }
  }

  private var items: [Item] {
    let removed = editing == nil ? app.hiddenShortcuts : hidden
    return shortcuts.filter { !removed.contains($0.id) }
  }

  private enum Step: Hashable {
    case shortcut(Item)
    case paperPage(String)
    case catalog(AppsDestination)
    case customize
  }

  /// Paper can navigate by breadcrumb or search. Project its existing path
  /// into the same stack so Back and the interactive pop gesture agree.
  private var stackPath: Binding<[Step]> {
    Binding {
      guard case .shortcut(.page(.paper))? = stack.first, app.paperNavigation.isCompact else { return stack }
      return Array(stack.prefix(1)) + app.paperNavigation.path.map(Step.paperPage)
    } set: { steps in
      if case .shortcut(.page(.paper))? = steps.first, app.paperNavigation.isCompact {
        app.paperNavigation.path = steps.dropFirst().compactMap {
          guard case .paperPage(let id) = $0 else { return nil }
          return id
        }
        stack = Array(steps.prefix(1))
      } else {
        stack = steps
      }
    }
  }

  /// Each action belongs to the page that issued it. A disappearing menu
  /// can't append a detail after Back, or after a different push won.
  private func openCatalog(_ destination: AppsDestination, from source: Step) {
    guard stack.last == source, app.selectedTab == .more else { return }
    stack.append(.catalog(destination))
  }

  var body: some View {
    NavigationStack(path: stackPath) {
      ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 14) {
          ForEach(items) { item in cardView(item) }
            .reorderable()
        }
        .reorderContainer(for: Item.self) { change in
          beginEditing()
          let order = MoreOrder(visible: items.map(\.id), hidden: hidden)
          switch change.destination.position {
          case .before(let target): editing = order.moving(change.sources, before: target)
          case .end: editing = order.moving(change.sources, before: nil)
          }
        }
        .onDragSessionUpdated { session in
          if session.phase == .active { beginEditing() }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 24)
      }
      .onAppear { app.paper.prepare() }
      .contentShape(Rectangle())
      .gesture(TapGesture().onEnded { finishEditing() }, isEnabled: editing != nil)
      .scrollIndicators(.hidden)
      .alightSurface(.page)
      .safeAreaInset(edge: .bottom, spacing: 0) { searchSurface }
      #if os(iOS)
        .toolbar(.hidden, for: .bottomBar)
        .toolbar(.visible, for: .tabBar)
      #endif
      .toolbar {
        ToolbarItem(placement: .sidebarButton) {
          if editing != nil {
            Menu {
              Button { stack = [.customize] } label: { Label("Customize Tab Bar", systemImage: "slider.horizontal.3") }
              ForEach(shortcuts.filter { hidden.contains($0.id) }) { item in
                Button { withAnimation(.snappy) { _ = hidden.remove(item.id) } } label: {
                  Label("Show \(item.title)", systemImage: "plus")
                }
              }
            } label: { Image(systemName: "plus").frame(minWidth: 42) }
            .accessibilityLabel("Customize shortcuts")
          } else {
            Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
              .accessibilityLabel("Open sidebar")
          }
        }
        ToolbarItem(placement: .primaryAction) {
          if editing != nil {
            Button {
              finishEditing()
            } label: {
              Image(systemName: "checkmark").fontWeight(.semibold).frame(minWidth: 42)
            }
            .accessibilityLabel("Done")
          } else {
            Button {
              if items.isEmpty { beginEditing() } else { stack = [.customize] }
            } label: { Image(systemName: "gearshape") }
              .accessibilityLabel("Customize More & Tab Bar")
          }
        }
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
      #endif
      .navigationDestination(for: Step.self) { step in
        Group {
          switch step {
          case .shortcut(let item):
            #if os(iOS)
              if reduceMotion {
                destinationView(item)
              } else {
                destinationView(item)
                  .background(ZoomDismissEdgeOnly(sources: zoomSources, id: item.id).allowsHitTesting(false))
                  .navigationTransition(.zoom(sourceID: item.id, in: cardZoom))
              }
            #else
              destinationView(item)
            #endif
          case .paperPage(let id): PaperScreen(navigation: app.paperNavigation, pushedPage: id)
          case .catalog(let page): AppsDestinationView(destination: page)
          case .customize: MoreCustomizeScreen()
          }
        }
        .environment(\.openAppsPage, OpenAppsPage { openCatalog($0, from: step) })
        .environment(\.popMoreDestination, MoreDestinationDismissAction { stack.removeAll() })
        #if os(iOS)
          .toolbar(.hidden, for: .tabBar)
        #endif
      }
    }
  }

  @ViewBuilder private func cardView(_ item: Item) -> some View {
    let label = MoreCard(title: item.title, systemImage: item.symbol, color: item.color, icon: item.icon) {
      guard editing == nil, stack.isEmpty, app.selectedTab == .more else { return }
      stack = [.shortcut(item)]
    }
    #if os(iOS)
      .background(MoreZoomSource(sources: zoomSources, id: item.id))
    #endif
    .matchedTransitionSource(id: item.id, in: cardZoom) { $0.clipShape(MoreCard.shape) }
    .contentShape(.dragPreview, MoreCard.shape)
    .accessibilityAction(named: "Reorder") { beginEditing() }
    .contextMenu {
      if editing == nil {
        let pinned = app.shortcutPinned(item.id)
        Button {
          app.setPinned(!pinned, key: item.id)
        } label: {
          Label(pinned ? "Remove from Tab Bar" : "Add to Tab Bar", systemImage: pinned ? "pin.slash" : "pin")
        }
        Button("Edit More", systemImage: "square.grid.2x2") { beginEditing() }
      }
    }
    label
      .overlay(alignment: .topLeading) {
        if editing != nil {
          Button {
            withAnimation(.snappy) { _ = hidden.insert(item.id) }
          } label: {
            Image(systemName: "minus")
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(.primary)
              .frame(width: 24, height: 24)
              .background(.regularMaterial, in: Circle())
              .frame(width: 44, height: 44)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .offset(x: -16, y: -16)
          .accessibilityLabel("Remove \(item.title) from More")
        }
      }
      .modifier(MoreJiggle(active: editing != nil && !reduceMotion))
  }

  private func finishEditing() {
    guard editing != nil else { return }
    app.reorderMore(items.map(\.id), hidden: hidden)
    withAnimation(.snappy) { editing = nil }
  }

  private func beginEditing() {
    guard editing == nil else { return }
    hidden = app.hiddenShortcuts
    withAnimation(.snappy) { editing = items.map(\.id) }
  }

  @ViewBuilder private func destinationView(_ item: Item) -> some View {
    switch item {
    case .page(let card): nestedDestination(card)
    case .plugin(let plugin):
      WasmAppScreen(appID: plugin.id, name: plugin.name)
    }
  }

  @ViewBuilder
  private func nestedDestination(_ destination: MoreDestination) -> some View {
    switch destination {
    case .paper:
      PaperScreen(navigation: app.paperNavigation)
    case .projects:
      ProjectsScreen()
    case .images:
      ImagesScreen()
    case .plugins:
      AppsScreen()
    case .customize:
      SettingsView { stack.removeAll() }
    case .space:
      LibraryScreen()
    case .work:
      WorkScreen()
    }
  }

  /// The grid's search capsule. It opens Harmony's real cross-conversation
  /// search rather than filtering only the eight cards, so the control is a
  /// search surface.
  private var searchSurface: some View {
    Button {
      if editing != nil { finishEditing() } else { presentFromShell(.search) }
    } label: {
      HStack {
        Image(systemName: "magnifyingglass")
          .font(.title3)
        Text("Search")
          .font(.body)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
        Image(systemName: "mic")
          .font(.title3)
      }
      .foregroundStyle(.primary)
      .padding(.horizontal, 18)
      .frame(height: 46)
      .composerGlass(radius: 23, resting: true)
      .shadow(color: .black.opacity(0.09), radius: 16, y: 4)
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 24)
    .padding(.bottom, DockedComposerMetrics.tabBarSpacing)
    .accessibilityLabel("Search Harmony")
  }
}

private struct MoreJiggle: ViewModifier {
  let active: Bool
  @State private var alternate = false

  func body(content: Content) -> some View {
    content.rotationEffect(.degrees(active ? (alternate ? 1.4 : -1.4) : 0))
      .onChange(of: active, initial: true) { _, running in
        if running {
          withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) { alternate = true }
        } else { alternate = false }
      }
  }
}
