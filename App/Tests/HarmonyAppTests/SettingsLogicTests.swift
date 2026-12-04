import AlightUIOutsiderUI
import Foundation
import HarmonyClient
import HarmonyCore
import Testing

@testable import HarmonyApp

@MainActor
struct SettingsLogicTests {
  @Test func modelGroupsPreserveServerOrderAndKeepUnlistedSavedRoutes() {
    let providers = [
      ProviderRecord(
        provider: "a", name: "A", available: true,
        models: [CatalogModel(model: "z", displayName: "Zed"), CatalogModel(model: "b", displayName: "Bee")]),
      ProviderRecord(
        provider: "off", name: "Off", available: false, models: [CatalogModel(model: "x", displayName: "X")]),
    ]
    let gone = ModelRoute(provider: "old", model: "m")
    let groups = SettingsModelOptions.groups(
      providers: providers, saved: [ModelRoute(provider: "a", model: "z"), gone, nil])
    #expect(groups.map(\.name) == ["A", "Unavailable"])
    #expect(groups[0].options.map(\.label) == ["Zed", "Bee"])
    #expect(SettingsModelOptions.route(forKey: "old:m", in: groups) == gone)
  }

  @Test func thinkingLabelsAndKeptLevel() {
    #expect(EffortLabel.label(nil) == "Default")
    #expect(EffortLabel.label("high") == "High")
    #expect(EffortLabel.kept("high", offered: ["low", "high"]) == "high")
    #expect(EffortLabel.kept("max", offered: ["low"]) == nil)
  }

  @Test func serverDraftNeedsHostAndPort() {
    #expect(
      ServerDraft(host: "h.example", port: "4433", trustRoots: "").endpoint
        == ServerEndpoint(host: "h.example", port: 4433, trustRoots: nil))
    #expect(ServerDraft(host: "", port: "4433", trustRoots: "").endpoint == nil)
    #expect(ServerDraft(host: "h", port: "x", trustRoots: "").endpoint == nil)
    #expect(ServerDraft(host: "h", port: "70000", trustRoots: "").endpoint == nil)
  }

  @Test func connectionSummaryNamesOfflineAndSyncing() {
    #expect(ConnectionSummary(state: .connected, isSynced: true).isOffline == false)
    #expect(ConnectionSummary(state: .connected, isSynced: false).title == "Syncing")
    let waiting = ConnectionSummary(state: .waiting(attempt: 2, delay: .seconds(8), reason: "refused"), isSynced: false)
    #expect(waiting.isOffline && waiting.detail?.contains("8s") == true)
  }

  @Test func connectionSummaryIsBusyOnlyWhileConnectingOrSyncing() {
    #expect(!ConnectionSummary(state: .connected, isSynced: true).isBusy)
    #expect(ConnectionSummary(state: .connected, isSynced: false).isBusy)
    #expect(ConnectionSummary(state: .connecting(attempt: 1), isSynced: false).isBusy)
    #expect(!ConnectionSummary(state: .idle, isSynced: false).isBusy)
  }

  @Test func deviceSettingsPersistAndFallBackToEnvironment() {
    let suite = "settings-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let first = DeviceSettings(
      defaults: defaults, environment: ["HARMONY_SYNC_HOST": "env.example", "HARMONY_SYNC_PORT": "5000"])
    #expect(first.serverHost == "env.example" && first.serverPort == 5000 && first.themeMode == .system)
    first.themeMode = .dark
    first.serverHost = "stored.example"
    let second = DeviceSettings(defaults: defaults, environment: [:])
    #expect(second.themeMode == .dark && second.serverHost == "stored.example")
  }
}
