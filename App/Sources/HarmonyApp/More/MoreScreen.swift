import AlightUIOutsiderUI
import HarmonyCore
import SwiftUI

/// The touch More tab: a two-column grid of the secondary surfaces, drawn as
/// quiet floating cards rather than another settings-style list.
struct MoreScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.presentFromShell) private var presentFromShell

  @AppStorage("harmony.more.cardOrder") private var savedOrder = ""
  @State private var showingCustomize = false
  @State private var openedDestination: MoreDestination?
  @Namespace private var cardZoom
  private var cards: [MoreDestination] { MoreDestination.ordered(savedOrder) }

  private var cardRows: [[MoreDestination]] {
    stride(from: 0, to: cards.count, by: 2).map { index in
      Array(cards[index..<min(index + 2, cards.count)])
    }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 14) {
          ForEach(Array(cardRows.enumerated()), id: \.offset) { _, row in
            HStack(spacing: 14) {
              ForEach(row, id: \.self) { card in
                cardView(card)
              }
              if row.count == 1 {
                Color.clear.frame(maxWidth: .infinity)
              }
            }
          }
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
          Button { showingCustomize = true } label: {
            Image(systemName: "gearshape")
              .font(.body.weight(.medium))
          }
          .accessibilityLabel("Customize More & Tab Bar")
        }
      }
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .navigationDestination(isPresented: $showingCustomize) {
        MoreCustomizeScreen(savedOrder: $savedOrder)
      }
    }
    #if os(iOS)
      .fullScreenCover(item: $openedDestination) { destination in
        nestedDestination(destination)
          .environment(\.popMoreDestination, MoreDestinationDismissAction { openedDestination = nil })
          .zoomDismissEdgeOnly()
          .navigationTransition(.zoom(sourceID: destination, in: cardZoom))
      }
    #else
      .sheet(item: $openedDestination) { destination in
        nestedDestination(destination)
          .environment(\.popMoreDestination, MoreDestinationDismissAction { openedDestination = nil })
          .frame(minWidth: 640, minHeight: 480)
      }
    #endif
  }

  private func cardView(_ card: MoreDestination) -> some View {
    let view = MoreCard(title: card.title, systemImage: card.symbol, color: card.color) {
      openedDestination = card
    }
    .contextMenu {
      if app.isPinned(card) {
        Button("Remove from Tab Bar", systemImage: "pin.slash") {
          app.unpin(card)
        }
      } else {
        Button("Add to Tab Bar", systemImage: "pin") {
          app.pin(card)
        }
      }
      Button("Customize & Reorder", systemImage: "slider.horizontal.3") {
        showingCustomize = true
      }
    }
    #if os(iOS)
      return view.matchedTransitionSource(id: card, in: cardZoom)
    #else
      return view
    #endif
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
