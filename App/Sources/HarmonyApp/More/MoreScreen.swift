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
  @State private var reordering = false
  private var cards: [MoreDestination] { MoreDestination.ordered(savedOrder) }

  private let columns = [
    GridItem(.flexible(), spacing: 14),
    GridItem(.flexible(), spacing: 14),
  ]

  var body: some View {
    ZStack(alignment: .top) {
      ScrollView {
        LazyVGrid(columns: columns, spacing: 14) {
          ForEach(cards, id: \.self) { card in
            MoreCard(title: card.title, systemImage: card.symbol, color: card.color) {
              if card == .customize { presentFromShell(.settings) } else { app.route = card.route }
            }
            .contextMenu {
              Button("Reorder", systemImage: "arrow.up.arrow.down") { reordering = true }
              let pinned = app.pinnedDestination == card
              Button(pinned ? "Unpin from tab bar" : "Pin to tab bar", systemImage: pinned ? "pin.slash" : "pin") {
                app.pin(pinned ? nil : card)
              }
            }
          }
        }
        .padding(.horizontal, 22)
        .padding(.top, 60)
        .padding(.bottom, 112)
      }
      .scrollIndicators(.hidden)
      .alightSurface(.page)
      .safeAreaInset(edge: .bottom, spacing: 0) { searchSurface }

      header
    }
    .sheet(isPresented: $reordering) {
      NavigationStack {
        SheetList {
          ForEach(cards, id: \.self) { card in
            Label(card.title, systemImage: card.symbol)
          }
          .onMove { offsets, destination in
            var order = cards
            order.move(fromOffsets: offsets, toOffset: destination)
            savedOrder = order.map(\.rawValue).joined(separator: ",")
          }
        }
        #if os(iOS)
          .environment(\.editMode, .constant(.active))
        #endif
        .navigationTitle("Reorder")
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { reordering = false }
          }
        }
      }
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
      .padding(.horizontal, 20)
      .frame(height: 48)
      .alightSurface(.glass(interactive: true), in: Capsule())
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 24)
    .padding(.bottom, 10)
    .accessibilityLabel("Search Harmony")
  }

  /// Floating circular chrome, matching the conversation surface's sidebar
  /// button and giving settings the same weight it has in the reference grid.
  private var header: some View {
    HStack {
      Button { openSidebar() } label: {
        SidebarGlyph()
          .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
          .glassCircle()
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Open sidebar")
      Spacer()
      Button { presentFromShell(.settings) } label: {
        Image(systemName: "gearshape")
          .font(.body.weight(.medium))
          .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
          .glassCircle()
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Settings")
    }
    .padding(.horizontal, 22)
    .padding(.top, 8)
  }
}
