import AlightUI
import HarmonyCore
import HarmonyClient
import HarmonyUI
import Foundation
import SwiftUI

/// An App's page (PLUGIN_ARCHITECTURE.md, The Plugins page): its icon, name
/// and maker, description, its UI and HSR components side by side, and its
/// information, with Try (or Enable and try) floating at the bottom and its
/// versions, disable and remove behind the gear.
struct PluginDetailView: View {
  let plugin: Plugin
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.showBanner) private var showBanner
  @State private var isRenamingPublisher = false
  @State private var publisherName = ""

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        PluginIconView(icon: plugin.icon, size: AppsStyle.heroIcon)
          .padding(.top, 20)
        Text(plugin.name)
          .font(AppsStyle.heroTitle)
          .padding(.top, 22)
        publisherLine
          .padding(.top, 4)

        if !plugin.prompts.isEmpty {
          PluginPromptCard(plugin: plugin, start: startChat)
            .padding(.top, 26)
        }
        ExpandableText(text: plugin.summary)
          .padding(.top, 30)

        if plugin.hasUI || plugin.hasPlugin {
          section("Components") {
            HStack(alignment: .top, spacing: 16) {
              if plugin.hasUI {
                PluginComponentTile(title: "UI", detail: "Open the app", systemImage: "macwindow", action: openUI)
              }
              if plugin.hasPlugin {
                PluginComponentTile(
                  title: "HSR", detail: "\(plugin.functions.count) functions", systemImage: "curlybraces"
                ) { open(.pluginHSR(plugin.id)) }
              }
            }
          }
        }
        if !plugin.skills.isEmpty {
          section("Skills") {
            ChipFlowLayout {
              ForEach(plugin.skills) { SkillChip(skill: $0) }
            }
          }
        }
        if !plugin.hostTools.isEmpty {
          section("Required tools") {
            PluginHostToolsList(tools: plugin.hostTools, devices: app.tunnelDevices.devices)
          }
        }
        section("Information") {
          PluginFactTable(facts: plugin.information)
        }
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 32)
    }
    .scrollIndicators(.hidden)
    // The hero already names the App: the bar shows it once the hero scrolls away.
    .scrollRevealedNavigationTitle(plugin.name)
    .background(AppsStyle.page.ignoresSafeArea())
    .safeAreaBar(edge: .bottom) {
      // An enabled App only offers Try; enabling is the one-time step.
      AppsActionButton(title: plugin.isEnabled ? "Try" : "Enable and try", action: tryIt)
    }
    .toolbar {
      ToolbarItem(placement: .primaryAction) { settings }
    }
    .errorBanner(app.apps.failure)
  }

  /// Versions, disable and remove.
  private var settings: some View {
    Menu {
      if plugin.isInstalled {
        if plugin.versions.count > 1 {
          Picker("Version", selection: Binding(
            get: { plugin.version },
            set: { app.apps.setVersion($0, for: plugin.id) }
          )) {
            ForEach(plugin.versions, id: \.self) { Text($0).tag($0) }
          }
        }
        if plugin.isAlwaysEnabled {
          EmptyView()
        } else if plugin.isEnabled {
          Button("Disable", systemImage: "pause.circle") { app.apps.setEnabled(false, for: plugin.id) }
        } else {
          Button("Enable", systemImage: "play.circle") { app.apps.setEnabled(true, for: plugin.id) }
        }
        if !plugin.isBuiltIn {
          Divider()
          Button("Remove", systemImage: "trash", role: .destructive) { app.apps.uninstall(plugin.id) }
        }
      } else {
        Button("Add", systemImage: "plus") { app.apps.install(plugin.id) }
      }
    } label: {
      Label("Settings", systemImage: "gearshape")
    }
    .labelStyle(.iconOnly)
  }

  private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      Text(title)
        .font(AppsStyle.sectionTitle)
        .accessibilityAddTraits(.isHeader)
      content()
    }
    .padding(.top, 40)
  }

  /// Enables the App when it is not, then opens its UI, or a new chat to use
  /// its functions when it has none.
  private func tryIt() {
    if !plugin.isInstalled {
      app.apps.install(plugin.id)
    } else if !plugin.isEnabled {
      app.apps.setEnabled(true, for: plugin.id)
    }
    if plugin.hasUI { openUI() } else { startChat("@\(plugin.name) ") }
  }

  private func openUI() {
    open(.wasmApp(plugin.id))
  }

  private func startChat(_ text: String) {
    app.startNewConversation(draft: text)
  }
}

extension PluginDetailView {
  /// "By Harmony"; a publisher's members (and the server's owner) can
  /// rename it there, for every App it publishes.
  @ViewBuilder fileprivate var publisherLine: some View {
    let line = Text("By \(plugin.publisher)").font(AppsStyle.body).foregroundStyle(.secondary)
    if plugin.canRenamePublisher {
      Menu {
        Button("Rename Publisher", systemImage: "pencil") {
          publisherName = plugin.publisher
          isRenamingPublisher = true
        }
      } label: {
        line
      }
      .alert("Rename Publisher", isPresented: $isRenamingPublisher) {
        TextField("Publisher name", text: $publisherName)
        Button("Cancel", role: .cancel) {}
        Button("Rename") { Task { await renamePublisher() } }
      } message: {
        Text("Every App \(plugin.publisher) publishes shows the new name.")
      }
    } else {
      line
    }
  }

  fileprivate func renamePublisher() async {
    do {
      try await app.connection.renamePublisher(PublisherRename(
        publisher: plugin.publisherID, name: publisherName,
        at: Int64((Date().timeIntervalSince1970 * 1000).rounded())))
    } catch {
      showBanner(.error("Couldn't rename the publisher: \(error.localizedDescription)"))
    }
  }
}
