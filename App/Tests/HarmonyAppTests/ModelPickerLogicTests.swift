import HarmonyCore
import Testing

@testable import HarmonyApp

@Suite struct ModelPickerLogicTests {
  private let a = ModelRoute(provider: "p", model: "a")
  private let b = ModelRoute(provider: "p", model: "b")

  @Test func chosenBeatsConversationBeatsHome() {
    let efforts: (ModelRoute) -> [String] = { _ in ["low", "high"] }
    let resolved = ModelSelection.resolve(
      chosen: .init(route: nil, thinking: nil), conversation: .init(route: a, thinking: "low"),
      home: .init(route: b, thinking: "high"), efforts: efforts)
    #expect(resolved == ModelSelection(route: a, thinking: "low"))
    let chosen = ModelSelection.resolve(
      chosen: .init(route: b, thinking: nil), conversation: .init(route: a, thinking: "low"),
      home: .init(route: nil, thinking: nil), efforts: efforts)
    #expect(chosen.route == b)
  }

  @Test func dropsLevelTheModelDoesNotOffer() {
    let resolved = ModelSelection.resolve(
      chosen: .init(route: a, thinking: "max"), conversation: .init(route: nil, thinking: nil),
      home: .init(route: nil, thinking: nil), efforts: { _ in ["low"] })
    #expect(resolved.thinking == nil)
  }

  @Test func levelAfterSwitchingModel() {
    #expect(ModelSelection.level(keeping: "high", offered: ["low", "high"]) == "high")
    #expect(ModelSelection.level(keeping: "max", offered: ["instant", "low"]) == "instant")
    #expect(ModelSelection.level(keeping: nil, offered: ["low", "high"]) == "low")
    #expect(ModelSelection.level(keeping: "x", offered: []) == nil)
  }

  @Test func groupsByNamespaceSkippingUnavailableAndDuplicates() {
    let one = CatalogModel(model: "m1", displayName: "M One", namespace: "Acme")
    let dup = CatalogModel(model: "m1b", displayName: "M One", namespace: "Acme")
    let two = CatalogModel(model: "m2", displayName: "M Two")
    let providers = [
      ProviderRecord(provider: "x", name: "X", available: true, models: [one, two]),
      ProviderRecord(provider: "y", name: "Y", available: true, models: [dup]),
      ProviderRecord(provider: "z", name: "Z", available: false, models: [CatalogModel(model: "q", displayName: "Q")]),
    ]
    let groups = ModelGroup.make(from: providers)
    #expect(groups.map(\.label) == ["Acme", "Other"])
    #expect(groups[0].entries.count == 1)
    #expect(ModelGroup.filter(groups, matching: "two").map(\.label) == ["Other"])
    #expect(ModelGroup.filter(groups, matching: "").count == 2)
  }

  @Test func levelNames() {
    #expect(ThinkingLevel("xhigh").displayName == "Extra High")
    #expect(ThinkingLevel("custom").displayName == "Custom")
  }
}
