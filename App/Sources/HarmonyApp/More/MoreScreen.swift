import AlightUIOutsiderUI
import HarmonyCore
import UniformTypeIdentifiers
import SwiftUI

/// The touch More tab: a two-column grid of the secondary surfaces, drawn as
/// quiet floating cards rather than another settings-style list.
struct MoreScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.presentFromShell) private var presentFromShell

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var cardZoom
  @State private var showingCustomize = false
  @State private var openedDestination: Item?
  @State private var editing: [String]?
  @State private var dragged: String?

  private enum Item: Identifiable, Hashable {
    case page(MoreDestination)
    case plugin(Plugin)

    var id: String {
      switch self {
      case .page(let value): value.rawValue
      case .plugin(let plugin): "app/" + plugin.id
      }
    }
  }

  private var items: [Item] {
    let builtins = MoreDestination.ordered("").map(Item.page)
    let installed = app.apps.installedPlugins.filter { $0.isEnabled && $0.hasUI }.map(Item.plugin)
    let all = builtins + installed
    var remaining = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    let ordered = (editing ?? app.moreOrder).compactMap { remaining.removeValue(forKey: $0) }
    return ordered + all.filter { remaining[$0.id] != nil }
  }

  private enum Step: Hashable {
    case shortcut(Item)
    case paperPage(String)
  }

  /// Paper can navigate by breadcrumb or search. Project its existing path
  /// into the same stack so Back and the interactive pop gesture agree.
  private var stackPath: Binding<[Step]> {
    Binding {
      guard let openedDestination else { return [] }
      var steps = [Step.shortcut(openedDestination)]
      if case .page(.paper) = openedDestination, app.paperNavigation.isCompact {
        steps += app.paperNavigation.path.map(Step.paperPage)
      }
      return steps
    } set: { steps in
      guard case .shortcut(let item)? = steps.first else {
        openedDestination = nil
        return
      }
      openedDestination = item
      if case .page(.paper) = item, app.paperNavigation.isCompact {
        app.paperNavigation.path = steps.dropFirst().compactMap {
          guard case .paperPage(let id) = $0 else { return nil }
          return id
        }
      }
    }
  }

  var body: some View {
    NavigationStack(path: stackPath) {
      ScrollView {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 14) {
          ForEach(items) { item in cardView(item) }
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
      .alightSurface(.page)
      .safeAreaInset(edge: .bottom, spacing: 0) { searchSurface }
      .toolbar {
        ToolbarItem(placement: .navigation) {
          Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
            .accessibilityLabel("Open sidebar")
        }
        ToolbarItem(placement: .primaryAction) {
          if editing != nil {
            Button {
              app.reorderMore(items.map(\.id))
              withAnimation(.snappy) { editing = nil; dragged = nil }
            } label: {
              Text("Done").foregroundStyle(Color.alightOnPrimary)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.alightPrimaryFill)
          } else {
            Button { showingCustomize = true } label: { Image(systemName: "gearshape") }
              .accessibilityLabel("Customize More & Tab Bar")
          }
        }
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .navigationDestination(isPresented: $showingCustomize) {
        MoreCustomizeScreen()
      }
      .navigationDestination(for: Step.self) { step in
        Group {
          switch step {
          case .shortcut(let item):
            #if os(iOS)
              if reduceMotion {
                destinationView(item)
              } else {
                destinationView(item)
                  .navigationTransition(.zoom(sourceID: item.id, in: cardZoom))
              }
            #else
              destinationView(item)
            #endif
          case .paperPage(let id): PaperScreen(navigation: app.paperNavigation, pushedPage: id)
          }
        }
        .environment(\.popMoreDestination, MoreDestinationDismissAction { openedDestination = nil })
        #if os(iOS)
          .toolbar(.hidden, for: .tabBar)
        #endif
      }
    }
  }

  @ViewBuilder private func cardView(_ item: Item) -> some View {
    let card = MoreDestination(rawValue: item.id)
    let plugin = card == nil ? app.apps.plugin(String(item.id.dropFirst(4))) : nil
    let label = MoreCard(title: card?.title ?? plugin?.name ?? item.id,
                         systemImage: card?.symbol ?? "app", color: card?.color ?? .primary, icon: plugin?.icon) {
      guard editing == nil else { return }
      openedDestination = item
    }
    .matchedTransitionSource(id: item.id, in: cardZoom) { $0.clipShape(MoreCard.shape) }
    .modifier(MoreJiggle(active: editing != nil && !reduceMotion && dragged != item.id))
    .accessibilityAction(named: "Reorder") { beginEditing() }
    .onDrag {
      beginEditing()
      dragged = item.id
      return NSItemProvider(object: item.id as NSString)
    }
    .onDrop(of: [.plainText], delegate: MoreDrop(id: item.id, order: $editing, dragging: $dragged))
    .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in beginEditing() })
    ZStack(alignment: .topTrailing) {
      label
      if let card, editing != nil {
        Button {
          if app.isPinned(card) { app.unpin(card) } else { app.pin(card) }
        } label: {
          Image(systemName: app.isPinned(card) ? "pin.slash.circle.fill" : "pin.circle.fill")
            .font(.title2)
            .symbolRenderingMode(.hierarchical)
            .frame(width: 44, height: 44)
        }
        .offset(x: 10, y: -12)
        .accessibilityLabel(app.isPinned(card) ? "Remove from Tab Bar" : "Add to Tab Bar")
      }
    }
  }

  private func beginEditing() {
    guard editing == nil else { return }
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
      SettingsView { openedDestination = nil }
    case .space:
      LibraryScreen()
    case .work:
      WorkScreen()
    }
  }

  /// The grid's search capsule. It opens Harmony's real cross-conversation
  /// search rather than filtering only the eight cards, so the control is a
  /// search surface, not decorative chrome.
  private var searchSurface: some View {
    Button { presentFromShell(.search) } label: {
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

private struct MoreDrop: DropDelegate {
  let id: String
  @Binding var order: [String]?
  @Binding var dragging: String?

  func dropEntered(info: DropInfo) {
    guard var items = order, let dragging, dragging != id,
          let from = items.firstIndex(of: dragging), let to = items.firstIndex(of: id) else { return }
    items.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
    withAnimation(.snappy) { order = items }
  }

  func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
  func performDrop(info: DropInfo) -> Bool {
    guard dragging != nil else { return false }
    dragging = nil
    return true
  }
}
