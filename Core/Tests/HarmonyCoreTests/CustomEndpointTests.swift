import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// Adding custom endpoints: the entitlement, the limits, what a computer may
/// connect to, and what builds from before endpoints read (docs/apps Data,
/// Custom endpoints).
@Suite("Custom endpoints", .timeLimit(.minutes(1)))
struct CustomEndpointTests {
  static let at: Int64 = 1_763_000_000_000
  static let secret = "sk-endpoint-secret"

  private func seed(_ harness: SyncHarness, owner: String = "ada", entitled: Bool = true) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(AccountRecord(
        owner: owner, tier: BuiltInPlans.defaultID,
        grants: entitled ? [Entitlement.customEndpoints.rawValue] : [], created: Self.at))
      for (device, platform, current) in [
        ("studio", TunnelPlatform.macOS, true), ("laptop", .macOS, true), ("old", .macOS, false),
        ("cloud", .linux, true),
      ] {
        var record = TunnelDeviceRecord(
          owner: owner, device: "\(owner)-\(device)", name: device, platform: platform, keyHash: "hash",
          created: Self.at, customEndpoints: current ? true : nil)
        if device == "cloud" { record.cloud = true }
        try await rows.save(record)
      }
    }
  }

  private func endpoint(
    _ id: String, owner: String = "ada", name: String, device: String, address: String = "http://127.0.0.1:1976/v1"
  ) -> ModelEndpointRecord {
    ModelEndpointRecord(
      owner: owner, device: device, endpoint: id, name: name, address: address, served: ["system"],
      created: Self.at, updated: Self.at)
  }

  private func mutate<Arguments: Encodable>(
    _ harness: SyncHarness, _ replica: Replica, _ name: HarmonyMutationName, _ arguments: Arguments
  ) async throws -> SyncMutationOutcome? {
    _ = try await harness.subscribe(replica, .account)
    let number = try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
    return SyncHarness.outcome(number, in: try await harness.sync(replica))
  }

  private func add(
    _ harness: SyncHarness, _ replica: Replica, address: String = "127.0.0.1:1976", device: String = "ada-studio",
    name: String = "Studio models", at: Int64 = CustomEndpointTests.at
  ) async throws -> SyncMutationOutcome? {
    try await mutate(harness, replica, .modelEndpointAdd, ModelEndpointAdd(
      request: UUID().uuidString.lowercased(), name: name, address: address, apiKey: Self.secret,
      device: device, at: at))
  }

  private func answer<Result: Decodable>(
    _ harness: SyncHarness, _ replica: Replica, _ query: HarmonyQueryName, _ arguments: Value = .null,
    as type: Result.Type = Result.self
  ) async throws -> Result {
    let (_, value) = try await harness.subscribe(replica, query, arguments)
    return try ValueDecoder().decode(Result.self, from: try #require(value))
  }

  private func addresses(_ harness: SyncHarness, _ replica: Replica, device: String) async throws -> [String] {
    try await answer(
      harness, replica, .endpointAddresses, try ValueEncoder().encode(TunnelDeviceTarget(device: device)))
  }

  private func failure(_ outcome: SyncMutationOutcome?) -> String {
    guard case .failure(let reason)? = outcome else { return "accepted" }
    return reason
  }

  @Test("a plan without custom endpoints cannot add one")
  func refused() async throws {
    let harness = try await SyncHarness()
    try await seed(harness, entitled: false)
    let replica = try await harness.replica("ada")
    let outcome = try await add(harness, replica)
    #expect(failure(outcome) == "Your plan doesn't include custom endpoints.")
    #expect(try await addresses(harness, replica, device: "ada-studio").isEmpty)
    await harness.close()
  }

  @Test("an endpoint being checked is allowed to its computer alone, and no answer holds the key")
  func allowed() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let replica = try await harness.replica("ada")
    guard case .value(let value)? = try await add(harness, replica) else {
      Issue.record("the endpoint was refused")
      return
    }
    #expect(!"\(value)".contains(Self.secret))
    #expect(try await addresses(harness, replica, device: "ada-studio") == ["http://127.0.0.1:1976/v1"])
    #expect(try await addresses(harness, replica, device: "ada-laptop").isEmpty)
    await harness.close()
  }

  @Test("Cloud, another account's computer and one too old are refused", arguments: [
    ("ada-cloud", "Cloud cannot reach"), ("bob-studio", "is not one of yours"), ("ada-old", "Update Harmony on old"),
  ])
  func computers(device: String, words: String) async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    try await seed(harness, owner: "bob")
    let replica = try await harness.replica("ada")
    let reason = failure(try await add(harness, replica, device: device))
    #expect(reason.contains(words), "\(reason)")
    await harness.close()
  }

  @Test("a computer saved as Cloud stays Cloud when saved again without saying so")
  func staysCloud() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let replica = try await harness.replica("ada")
    _ = try await mutate(harness, replica, .tunnelDeviceSave, TunnelDeviceSave(
      device: "ada-cloud", name: "cloud", platform: .linux, keyHash: "hash", at: Self.at))
    let saved = try await harness.find(TunnelDeviceRecord.Key(owner: "ada", device: "ada-cloud"))
    #expect(saved?.isCloud == true)
    await harness.close()
  }

  @Test("a link-local address is refused when it is added")
  func linkLocal() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let replica = try await harness.replica("ada")
    let reason = failure(try await add(harness, replica, address: "http://169.254.169.254/latest"))
    #expect(reason != "accepted")
    await harness.close()
  }

  @Test("an account checks two endpoints at once and keeps ten")
  func limits() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let replica = try await harness.replica("ada")
    #expect(failure(try await add(harness, replica, address: "127.0.0.1:1", name: "a")) == "accepted")
    #expect(failure(try await add(harness, replica, address: "127.0.0.1:2", name: "b")) == "accepted")
    #expect(failure(try await add(harness, replica, address: "127.0.0.1:3", name: "c")).hasPrefix("Wait for"))
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for request in try await rows.endpointRequests(of: "ada") { try await rows.removeEndpointRequest(request) }
      for index in 0..<10 {
        try await rows.save(endpoint(
          "e\(index)", name: "kept \(index)", device: "ada-studio", address: "http://127.0.0.1:\(index + 10)/v1"))
      }
    }
    let other = try await harness.replica("ada")
    #expect(failure(try await add(harness, other, address: "127.0.0.1:1", name: "d")).hasPrefix("You can keep 10"))
    // Adding one of them again replaces it.
    #expect(failure(try await add(harness, other, address: "127.0.0.1:10", name: "kept 0")) == "accepted")
    await harness.close()
  }

  @Test("starting a sign-in ends a stale check's address and key")
  func stale() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let replica = try await harness.replica("ada")
    #expect(failure(try await add(harness, replica)) == "accepted")
    let request = try #require(try await harness.server.change { run in
      try await HarmonyRows(run).endpointRequests(of: "ada").first?.request
    })
    _ = try await mutate(harness, replica, .modelLoginStart, ModelLoginStart(
      request: UUID().uuidString.lowercased(), provider: .claude, port: 54545, at: Self.at + 86_400_000,
      device: "ada-studio"))
    #expect(try await addresses(harness, replica, device: "ada-studio").isEmpty)
    let key = ModelSecretRecord.Key(owner: "ada", holder: request, name: ModelSecretRecord.Name.pendingKey)
    #expect(try await harness.find(key) == nil)
    await harness.close()
  }

  @Test("removing a computer removes its endpoints, checks and keys")
  func computerRemoved() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(endpoint("one", name: "Studio", device: "ada-studio"))
      try await rows.save(ModelSecretRecord(
        owner: "ada", holder: "one", name: ModelSecretRecord.Name.apiKey, value: Self.secret))
    }
    let replica = try await harness.replica("ada")
    #expect(failure(try await add(harness, replica, address: "127.0.0.1:2", name: "new")) == "accepted")
    _ = try await mutate(harness, replica, .tunnelDeviceDelete, TunnelDeviceTarget(device: "ada-studio"))
    #expect(try await addresses(harness, replica, device: "ada-studio").isEmpty)
    let left = try await harness.server.change { run in
      let rows = HarmonyRows(run)
      let secrets = try await rows.all(ModelSecretRecord.self)
      return try await rows.endpoints(of: "ada").count + rows.endpointRequests(of: "ada").count + secrets.count
    }
    #expect(left == 0)
    await harness.close()
  }

  @Test("removing an endpoint removes its key and its computer's permission")
  func removal() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(endpoint("one", name: "Studio", device: "ada-studio"))
      try await rows.save(ModelSecretRecord(
        owner: "ada", holder: "one", name: ModelSecretRecord.Name.apiKey, value: Self.secret))
    }
    let replica = try await harness.replica("ada")
    _ = try await mutate(harness, replica, .modelEndpointRemove, ModelEndpointTarget(endpoint: "one"))
    #expect(try await addresses(harness, replica, device: "ada-studio").isEmpty)
    let key = ModelSecretRecord.Key(owner: "ada", holder: "one", name: ModelSecretRecord.Name.apiKey)
    #expect(try await harness.find(key) == nil)
    await harness.close()
  }

  @Test("harmony-rows refuses the table of secrets")
  func secretsRefused() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    try await harness.server.change { run in
      try await HarmonyRows(run).save(ModelSecretRecord(
        owner: "ada", holder: "one", name: ModelSecretRecord.Name.apiKey, value: Self.secret))
    }
    let replica = try await harness.replica("ada")
    let (_, value) = try await harness.subscribe(
      replica, .rows, try ValueEncoder().encode(RowsQuery(table: "model_secrets")))
    #expect(!"\(String(describing: value))".contains(Self.secret))
    await harness.close()
  }

  @Test("a build from before endpoints reads the whole login list, and sees none of them")
  func oldBuild() async throws {
    /// The providers such a build knows.
    enum OldProvider: String, Decodable { case claude, openai, nvidiaNIM, openRouter, devin }
    struct OldLogin: Decodable {
      var login: String
      var provider: OldProvider
    }
    let harness = try await SyncHarness()
    try await seed(harness)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(ModelLoginRecord(
        owner: "ada", login: "claude", provider: .claude, email: "a@example.com", order: 0, access: "t",
        refresh: "r", expires: .max, created: Self.at, updated: Self.at))
      try await rows.save(endpoint("one", name: "Studio", device: "ada-studio"))
    }
    let replica = try await harness.replica("ada")
    let logins: [OldLogin] = try await answer(harness, replica, .modelLogins)
    #expect(logins.map(\.login) == ["claude"])
    let providers: [ProviderRecord] = try await answer(harness, replica, .models)
    #expect(!providers.contains { $0.provider == "custom" })
    await harness.close()
  }

  @Test("two endpoints may serve a model of one id, and a plan that lost them offers none")
  func catalog() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(endpoint("one", name: "Studio", device: "ada-studio"))
      try await rows.save(endpoint("two", name: "Laptop", device: "ada-laptop"))
    }
    let replica = try await harness.replica("ada")
    let endpoints: [ModelEndpoint] = try await answer(harness, replica, .modelEndpoints)
    let listed = try #require(EndpointCatalog.adding(endpoints, to: []).first { $0.provider == "custom" }).models
    #expect(listed.map(\.model).sorted() == ["one/system", "two/system"])
    #expect(listed.map(\.namespace).compactMap(\.self).sorted() == ["Laptop", "Studio"])
    let without = endpoints.map { endpoint in
      var endpoint = endpoint
      endpoint.allowed = false
      return endpoint
    }
    #expect(EndpointCatalog.adding(without, to: []).isEmpty)
    await harness.close()
  }

  @Test("a model's own size wins over the endpoint's, which wins over the list's, then the assumed one")
  func precedence() {
    var record = endpoint("one", name: "Studio", device: "ada-studio")
    record.served = ["system", "pcc"]
    #expect(EndpointContext.tokens(of: "system", on: record) == EndpointContext.assumed)
    record.modelContexts = [ModelContextSize(model: "system", tokens: 8_000)]
    #expect(EndpointContext.tokens(of: "system", on: record) == 8_000)
    record.contextSize = 16_000
    #expect(EndpointContext.tokens(of: "system", on: record) == 16_000)
    record.setContexts = [ModelContextSize(model: "system", tokens: 4_096)]
    #expect(EndpointContext.tokens(of: "system", on: record) == 4_096)
    #expect(EndpointContext.tokens(of: "pcc", on: record) == 16_000)
    // What a model has with nothing set for it alone, as the app shows it.
    #expect(EndpointContext.inheritedTokens(of: "system", on: ModelEndpoint(record, allowed: true)) == 16_000)
  }

  @Test("the person sets and clears one model's size, and an unknown model is refused")
  func modelSize() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let record = endpoint("one", name: "Studio", device: "ada-studio")
    try await harness.server.change { run in try await HarmonyRows(run).save(record) }
    let replica = try await harness.replica("ada")
    func set(_ size: Int64?, _ model: String?) async throws -> SyncMutationOutcome? {
      try await mutate(
        harness, replica, .modelEndpointContext, ModelEndpointContext(endpoint: "one", contextSize: size, model: model))
    }
    func stored() async throws -> ModelEndpoint {
      let endpoints = try await answer(harness, replica, .modelEndpoints, as: [ModelEndpoint].self)
      return try #require(endpoints.first)
    }
    _ = try await set(32_768, "system")
    #expect(try await stored().setContexts == [ModelContextSize(model: "system", tokens: 32_768)])
    #expect(try await stored().contextSize == nil)
    #expect(failure(try await set(32_768, "other")).contains("does not list"))
    #expect(failure(try await set(1, "system")) != "accepted")
    _ = try await set(nil, "system")
    #expect(try await stored().setContexts == nil)
    await harness.close()
  }

  @Test("the person turns the light version on and off for one model")
  func lightOption() async throws {
    let harness = try await SyncHarness()
    try await seed(harness)
    let record = endpoint("one", name: "Studio", device: "ada-studio")
    try await harness.server.change { run in try await HarmonyRows(run).save(record) }
    let replica = try await harness.replica("ada")
    func set(_ light: Bool, _ model: String) async throws -> SyncMutationOutcome? {
      try await mutate(
        harness, replica, .modelEndpointLight, ModelEndpointLight(endpoint: "one", model: model, light: light))
    }
    func stored() async throws -> [String]? {
      try await answer(harness, replica, .modelEndpoints, as: [ModelEndpoint].self).first?.lightModels
    }
    _ = try await set(true, "system")
    #expect(try await stored() == ["system"])
    #expect(failure(try await set(true, "other")).contains("does not list"))
    _ = try await set(false, "system")
    #expect(try await stored() == nil)
    await harness.close()
  }

  @Test("the light version applies from its smallest size and never to a reply that needs its tools")
  func forms() {
    let light = EndpointContext.smallestLight
    let whole = EndpointContext.smallestWholePrompt
    #expect(EndpointContext.form(for: light - 1, light: true, needsTools: false) == .short)
    #expect(EndpointContext.form(for: light, light: true, needsTools: false) == .light)
    #expect(EndpointContext.form(for: 1_000_000, light: true, needsTools: false) == .light)
    #expect(EndpointContext.form(for: whole - 1, light: false, needsTools: false) == .short)
    #expect(EndpointContext.form(for: whole, light: false, needsTools: false) == .whole)
    #expect(EndpointContext.form(for: light, light: true, needsTools: true) == .short)
    #expect(EndpointContext.form(for: whole, light: true, needsTools: true) == .whole)
  }

  @Test("a window compacts at 95 percent and is fitted up to the largest fitted size, at seven tenths above")
  func compaction() {
    let largest = EndpointContext.largestFitted
    let fitted = AgentContextPolicy.endpoint(tokens: largest, summaryModels: [])
    #expect(fitted.fitsWindow)
    #expect(fitted.compactAtTokens == largest * 95 / 100)
    let large = AgentContextPolicy.endpoint(tokens: largest + 1, summaryModels: [])
    #expect(!large.fitsWindow)
    #expect(large.compactAtTokens == (largest + 1) / 10 * 7)
  }
}
