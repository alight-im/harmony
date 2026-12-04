import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// The Apps page: Apps or skills, picked from the large title's menu (the
/// system's title menu, as Files and Photos do), with the search field at
/// the bottom. The title is the page's navigation title, so the back button
/// and its long-press menu name it on every page pushed over it. Plugin pages push onto its own stack, so the
/// system back button and swipe-back work.
struct AppsScreen: View {
  @Namespace private var iconZoom
  @Environment(AppModel.self) private var app
  @Environment(\.popMoreDestination) private var returnToMore
  @Environment(\.openSidebar) private var openSidebar
  /// Set when shown as a modal: a close button replaces the sidebar's.
  var close: (() -> Void)?
  @State private var kind = AppsKind.apps
  @State private var query = ""
  @State private var path: [AppsDestination] = []

  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        Group {
          switch kind {
          case .apps: PluginsHome(query: query, open: open)
          case .skills: SkillsHome(query: query, open: open)
          }
        }
        .padding(.horizontal, AppsStyle.margin)
        .padding(.top, 12)
        .padding(.bottom, 24)
      }
      .scrollIndicators(.hidden)
      .alightSurface(.page)
      .harmonyPageSearchable(text: $query, prompt: kind.searchPrompt)
      .navigationTitle(kind.title)
      .toolbar { toolbar }
      .alightToolbar(titleMenu: { kindPicker })
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .navigationDestination(for: AppsDestination.self) { destination in
        AppsDestinationView(destination: destination, open: open)
      }
    }
    .environment(\.pluginIconZoom, iconZoom)
    .onChange(of: kind) { query = "" }
  }

  private var kindPicker: some View {
    Picker("Show", selection: $kind) {
      ForEach(AppsKind.allCases) { Text($0.title).tag($0) }
    }
  }

  private func open(_ destination: AppsDestination) {
    withAnimation(.snappy) { path.append(destination) }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let close {
      ToolbarItem(placement: .cancellationAction) {
        Button(action: close) { Image(systemName: "xmark") }
          .accessibilityLabel("Close")
      }
    } else if let returnToMore {
      ToolbarItem(placement: .navigation) {
        Button { returnToMore() } label: { Image(systemName: "chevron.backward").reportsToolbarButtonRow() }
          .accessibilityLabel("Back")
      }
    } else if Platform.isTouchDevice {
      ToolbarItem(placement: .navigation) {
        Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
          .accessibilityLabel("Open sidebar")
      }
    }
  }
}

extension EnvironmentValues {
  @Entry var pluginIconZoom: Namespace.ID?
}

extension View {
  @ViewBuilder func pluginSource(_ id: UUID, in zoom: Namespace.ID?) -> some View {
    if let zoom { matchedTransitionSource(id: id, in: zoom) } else { self }
  }
}
