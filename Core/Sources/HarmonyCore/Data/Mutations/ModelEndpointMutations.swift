import Foundation
import KwiftDB

/// Adding, sizing and removing custom endpoints (docs/apps Data, Custom
/// endpoints).
enum ModelEndpointMutations {
  /// What a refusal says when the plan lacks custom endpoints.
  static let notIncluded = "Your plan doesn't include custom endpoints."
  /// The most endpoints one account keeps.
  static let maximumEndpoints = 10
  /// The most of one account's endpoints checked at once.
  static let maximumChecks = 2

  /// Asks the server to check an endpoint; it saves it only when the
  /// computer lists its models.
  ///
  /// Never run by a device's replica, so the key is written to nothing there
  /// beyond the queued mutation itself, which is dropped once answered.
  static let add = MutationFunction(name: HarmonyMutationName.modelEndpointAdd.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let input = try Check.arguments(ModelEndpointAdd.self, from: arguments)
    try Check.id(input.request, "request")
    let rows = HarmonyRows(run)
    guard try await BotAccess.allows(.customEndpoints, owner: owner, rows: rows) else {
      throw FunctionFailure.refused(notIncluded)
    }
    let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 40 else {
      throw FunctionFailure.refused("Name the endpoint, in at most 40 characters.")
    }
    let address: EndpointAddress
    do { address = try EndpointAddress(input.address) } catch {
      throw FunctionFailure.refused(error.localizedDescription)
    }
    let apiKey = input.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard apiKey.count <= 4_096, !apiKey.contains(where: \.isWhitespace) else {
      throw FunctionFailure.refused("The key is too long or has spaces in it.")
    }
    try check(input.contextSize)
    try await requireComputer(input.device, of: owner, rows: rows)
    try await rows.removeStaleEndpointRequests(of: owner, at: input.at, lifetime: ModelLoginMutations.requestLifetime)
    let requests = try await rows.endpointRequests(of: owner)
    guard !requests.contains(where: { $0.request == input.request }) else {
      throw FunctionFailure.refused("request already exists")
    }
    let checking = requests.filter { !$0.state.isFinal }
    guard checking.count < maximumChecks else {
      throw FunctionFailure.refused("Wait for the endpoints being checked, then add this one.")
    }
    let endpoints = try await rows.endpoints(of: owner)
    let replaces = endpoints.first { $0.device == input.device && $0.address == address.description }
    guard replaces != nil || endpoints.count + checking.count < maximumEndpoints else {
      throw FunctionFailure.refused("You can keep \(maximumEndpoints) endpoints. Remove one first.")
    }
    let taken = endpoints.contains {
      $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.endpoint != replaces?.endpoint
    }
    guard !taken else { throw FunctionFailure.refused("You already have an endpoint named \(name).") }
    let record = ModelEndpointRequestRecord(
      owner: owner, request: input.request, name: name, address: address.description, device: input.device,
      contextSize: input.contextSize, created: input.at)
    try await rows.save(record)
    if !apiKey.isEmpty {
      try await rows.save(ModelSecretRecord(
        owner: owner, holder: input.request, name: ModelSecretRecord.Name.pendingKey, value: apiKey))
    }
    return try Check.answer(record)
  }

  static let context = MutationFunction(name: HarmonyMutationName.modelEndpointContext.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let input = try Check.arguments(ModelEndpointContext.self, from: arguments)
    let rows = HarmonyRows(run)
    try check(input.contextSize)
    // A replica may not hold the row yet; the server, which does, decides.
    guard var record = try await rows.endpoint(input.endpoint, of: owner) else { return .null }
    if let model = input.model {
      let known = record.served.contains(model) || record.setContexts?.contains { $0.model == model } == true
      guard known else { throw FunctionFailure.refused("\(record.name) does not list a model named \(model).") }
      var sizes = (record.setContexts ?? []).filter { $0.model != model }
      if let size = input.contextSize { sizes.append(ModelContextSize(model: model, tokens: size)) }
      record.setContexts = sizes.isEmpty ? nil : sizes.sorted { $0.model < $1.model }
    } else {
      record.contextSize = input.contextSize
    }
    try await rows.save(record)
    return .bool(true)
  }

  static let light = MutationFunction(name: HarmonyMutationName.modelEndpointLight.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let input = try Check.arguments(ModelEndpointLight.self, from: arguments)
    let rows = HarmonyRows(run)
    // A replica may not hold the row yet; the server, which does, decides.
    guard var record = try await rows.endpoint(input.endpoint, of: owner) else { return .null }
    guard record.served.contains(input.model) || record.lightModels?.contains(input.model) == true else {
      throw FunctionFailure.refused("\(record.name) does not list a model named \(input.model).")
    }
    var models = (record.lightModels ?? []).filter { $0 != input.model }
    if input.light { models.append(input.model) }
    record.lightModels = models.isEmpty ? nil : models.sorted()
    try await rows.save(record)
    return .bool(true)
  }

  static let remove = MutationFunction(name: HarmonyMutationName.modelEndpointRemove.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ModelEndpointTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    if let record = try await rows.endpoint(target.endpoint, of: owner) {
      try await rows.removeEndpoint(record)
    }
    return .bool(true)
  }

  /// An endpoint is reached by one of the person's own computers, never from
  /// inside the Cloud's network.
  private static func requireComputer(_ device: String, of owner: String, rows: HarmonyRows) async throws {
    try Check.id(device, "device")
    guard let computer = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: device)) else {
      throw FunctionFailure.refused("the computer \(device) is not one of yours")
    }
    guard !computer.isCloud else {
      throw FunctionFailure.refused("Choose one of your own computers: Cloud cannot reach a custom endpoint.")
    }
    guard computer.customEndpoints == true else {
      throw FunctionFailure.refused("Update Harmony on \(computer.name) to reach custom endpoints from it.")
    }
  }

  private static func check(_ size: Int64?) throws {
    guard let size, !EndpointContext.settable.contains(size) else { return }
    throw FunctionFailure.refused(
      "A context size is between \(EndpointContext.settable.lowerBound) and \(EndpointContext.settable.upperBound) tokens.")
  }
}
