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
  @Environment(\.popMoreDestination) private var returnToMore
  @Environment(\.openSidebar) private var openSidebar
  /// Set when shown as a modal: a close button replaces the sidebar's.
  var close: (() -> Void)?
  @State private var kind = AppsKind.apps
  @State private var query = ""

  @State private var path: [AppsDestination] = []

  var body: some View {
    if returnToMore != nil {
      catalog
    } else {
      NavigationStack(path: $path) {
        catalog
          .environment(\.openAppsPage, OpenAppsPage { page in
            if path.isEmpty { path.append(page) }
          })
          .navigationDestination(for: AppsDestination.self) { page in
            AppsDestinationView(destination: page)
              .environment(\.openAppsPage, OpenAppsPage { next in
                if path.last == page { path.append(next) }
              })
          }
      }
    }
  }

  private var catalog: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        switch kind {
        case .apps: PluginsHome(query: query)
        case .skills: SkillsHome(query: query)
        }
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
    }
    .alightSurface(.page)
    .harmonyPageSearchable(text: $query, prompt: kind.searchPrompt)
    .navigationTitle(kind.title)
    .toolbar { toolbar }
    .alightToolbar(titleMenu: { kindPicker })
    #if os(iOS)
      .navigationBarTitleDisplayMode(.large)
    #endif
    .onChange(of: kind) { query = "" }
  }

  private var kindPicker: some View {
    Picker("Show", selection: $kind) {
      ForEach(AppsKind.allCases) { Text($0.title).tag($0) }
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let close {
      ToolbarItem(placement: .cancellationAction) {
        Button(action: close) { Image(systemName: "xmark") }
          .accessibilityLabel("Close")
      }
    } else if returnToMore == nil, Platform.isTouchDevice {
      ToolbarItem(placement: .sidebarButton) {
        Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
          .accessibilityLabel("Open sidebar")
      }
    }
  }
}
