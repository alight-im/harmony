import AlightUI
import HarmonyCore
import SwiftUI

/// The touch More tab: a two-column grid of the secondary surfaces, drawn as
/// quiet floating cards rather than another settings-style list.
struct MoreScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  @Environment(\.presentFromShell) private var presentFromShell

  private let columns = [
    GridItem(.flexible(), spacing: 14),
    GridItem(.flexible(), spacing: 14),
  ]

  var body: some View {
    ZStack(alignment: .top) {
      ScrollView {
        LazyVGrid(columns: columns, spacing: 14) {
          MoreCard(title: "Space", systemImage: "doc.richtext", color: .yellow) {
            app.route = .paper
          }
          MoreCard(title: "Projects", systemImage: "folder.fill", color: .blue) {
            app.route = .projects
          }
          MoreCard(title: "Images", systemImage: "photo.stack.fill", color: .cyan) {
            app.route = .images
          }
          MoreCard(title: "Plugins", systemImage: "puzzlepiece.extension.fill", color: .mint) {
            app.route = .apps
          }
          MoreCard(title: "Customize", systemImage: "slider.horizontal.3", color: .purple) {
            presentFromShell(.settings)
          }
          MoreCard(title: "Library", systemImage: "books.vertical.fill", color: .blue) {
            app.route = .library
          }
          MoreCard(title: "Memory", systemImage: "brain.head.profile", color: .pink) {
            app.route = .memory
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
      .glassEffect(.regular.interactive(), in: Capsule())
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
          .frame(width: Constants.floatingButtonSize, height: Constants.floatingButtonSize)
          .glassEffect(.regular.interactive(), in: Circle())
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Open sidebar")
      Spacer()
      Button { presentFromShell(.settings) } label: {
        Image(systemName: "gearshape")
          .font(.body.weight(.medium))
          .frame(width: Constants.floatingButtonSize, height: Constants.floatingButtonSize)
          .glassEffect(.regular.interactive(), in: Circle())
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Settings")
    }
    .padding(.horizontal, 22)
    .padding(.top, 8)
  }
}
