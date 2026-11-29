import HarmonyCore
import HarmonyClient
import SwiftUI

/// The Apps page: Apps or skills, picked from the large title's menu (the
/// system's title menu, as Files and Photos do), with the search field at
/// the bottom. The title is the page's navigation title, so the back button
/// and its long-press menu name it on every page pushed over it. Plugin pages push onto its own stack, so the
/// system back button and swipe-back work.
struct AppsScreen: View {
  @Environment(AppModel.self) private var app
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
      .background(AppsStyle.page.ignoresSafeArea())
      .harmonyPageSearchable(text: $query, prompt: kind.searchPrompt)
      .navigationTitle(kind.title)
      // The collapsed title's menu; a large title has none of its own, so
      // the large title is a menu too (the toolbar's large-title slot).
      .toolbarTitleMenu { kindPicker }
      .toolbar { toolbar }
      #if os(iOS)
        .toolbar {
          ToolbarItem(placement: .largeTitle) {
            // At the leading edge, as every large title; the slot centers
            // what it is given.
            Menu { kindPicker } label: {
              HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(kind.title).font(.largeTitle.bold())
                Image(systemName: "chevron.down").font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
              }
              .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHint("Shows Apps or Skills")
          }
        }
      #endif
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .navigationDestination(for: AppsDestination.self) { destination in
        AppsDestinationView(destination: destination, open: open)
      }
    }
    .onChange(of: kind) { query = "" }
  }

  private var kindPicker: some View {
    Picker("Show", selection: $kind) {
      ForEach(AppsKind.allCases) { Text($0.title).tag($0) }
    }
  }

  private func open(_ destination: AppsDestination) {
    path.append(destination)
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    if let close {
      ToolbarItem(placement: .cancellationAction) {
        Button(action: close) { Image(systemName: "xmark") }
          .accessibilityLabel("Close")
      }
    } else if Platform.isTouchDevice {
      ToolbarItem(placement: .navigation) {
        Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
          .accessibilityLabel("Open sidebar")
      }
    }
  }
}
