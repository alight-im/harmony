import Foundation
import KwiftDB

/// `harmony-model-login-start`, `-key`, `-finish`, `-delete` and `-order`
/// (docs/DATA.md, Model logins).
enum ModelLoginMutations {
  /// How long a sign-in may wait for its browser, in milliseconds.
  static let requestLifetime: Int64 = 10 * 60 * 1000

  static let start = MutationFunction(name: HarmonyMutationName.modelLoginStart.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let start = try Check.arguments(ModelLoginStart.self, from: arguments)
    try Check.id(start.request, "request")
    guard (1...65_535).contains(start.port) else { throw FunctionFailure.refused("invalid port") }
    let rows = HarmonyRows(run)
    for stale in try await rows.all(ModelLoginRequestRecord.self, where: [.equals("owner", owner)])
    where start.at - stale.created > requestLifetime {
      try await rows.remove(stale.key)
    }
    let record = ModelLoginRequestRecord(
      owner: owner, request: start.request, provider: start.provider, port: start.port,
      created: start.at)
    try await rows.save(record)
    return try Check.answer(ModelLoginRequest(record))
  }

  static let key = MutationFunction(name: HarmonyMutationName.modelLoginKey.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let input = try Check.arguments(ModelLoginKey.self, from: arguments)
    guard input.provider.usesAPIKey else {
      throw FunctionFailure.refused("\(input.provider.title) signs in with its account, not an API key")
    }
    let apiKey = input.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !apiKey.isEmpty, apiKey.count <= 4_096, !apiKey.contains(where: \.isWhitespace) else {
      throw FunctionFailure.refused("enter a valid \(input.provider.title) API key")
    }
    let rows = HarmonyRows(run)
    let allLogins = try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)])
    let logins = allLogins.filter { $0.provider == input.provider }
    let existing = logins.first { $0.access == apiKey }
    let requestedLabel = input.label.trimmingCharacters(in: .whitespacesAndNewlines)
    let label =
      requestedLabel.isEmpty
      ? existing?.email ?? "\(input.provider.title) key \(logins.count + 1)"
      : requestedLabel
    guard label.count <= 80 else { throw FunctionFailure.refused("the login name is too long") }
    let record = ModelLoginRecord(
      owner: owner,
      login: existing?.login ?? UUID().uuidString.lowercased(),
      provider: input.provider,
      email: label,
      order: existing?.order ?? ((logins.map(\.order).max() ?? -1) + 1),
      access: apiKey,
      refresh: "",
      expires: .max,
      windows: existing?.windows,
      limited: existing?.limited,
      quotaUpdated: existing?.quotaUpdated,
      created: existing?.created ?? input.at,
      updated: input.at)
    try await rows.save(record)
    return try Check.answer(ModelLogin(record))
  }

  static let finish = MutationFunction(name: HarmonyMutationName.modelLoginFinish.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let finish = try Check.arguments(ModelLoginFinish.self, from: arguments)
    let rows = HarmonyRows(run)
    // A replica may not hold the row yet; the server, which does, decides.
    guard
      var record = try await rows.find(
        ModelLoginRequestRecord.Key(owner: owner, request: finish.request))
    else {
      return .null
    }
    guard record.state == .open, record.code == nil else {
      throw FunctionFailure.refused("sign-in already finished")
    }
    if let code = finish.code, !code.isEmpty, finish.error == nil {
      record.code = code
      record.returnedState = finish.state
      // A later sign-in's callback may leave out the client id the server
      // already gave the request.
      record.client = finish.client ?? record.client
    } else {
      record = record.settled(.failed, error: finish.error ?? "The sign-in returned no code.")
    }
    try await rows.save(record)
    return try Check.answer(ModelLoginRequest(record))
  }

  static let delete = MutationFunction(name: HarmonyMutationName.modelLoginDelete.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ModelLoginTarget.self, from: arguments)
    try await HarmonyRows(run).remove(ModelLoginRecord.Key(owner: owner, login: target.login))
    return .bool(true)
  }

  static let order = MutationFunction(name: HarmonyMutationName.modelLoginOrder.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let order = try Check.arguments(ModelLoginOrder.self, from: arguments)
    let rows = HarmonyRows(run)
    for (position, login) in order.logins.enumerated() {
      guard var record = try await rows.find(ModelLoginRecord.Key(owner: owner, login: login))
      else { continue }
      guard record.order != Int64(position) else { continue }
      record.order = Int64(position)
      try await rows.save(record)
    }
    return .bool(true)
  }
}
