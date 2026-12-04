import HarmonyCore

/// The worker's mutations for model logins (docs/DATA.md, Model logins).
/// Each is idempotent: running one twice leaves the same rows.
enum ModelLoginWorkerMutations {
  /// Creates or replaces a login: a sign-in's new tokens, or a refresh's.
  static func save(_ rows: HarmonyRows, _ record: ModelLoginRecord) async throws {
    try await rows.save(record)
  }

  /// Deletes rows of the logins table that no longer decode as a login, so
  /// one alien row cannot poison every typed read of the table. Answers how
  /// many it deleted.
  static func prune(_ rows: HarmonyRows, _: ModelLoginsPrune) async throws -> Int {
    try await rows.removeUnreadable(ModelLoginRecord.self)
  }

  /// Sets the models a login serves; a login removed meanwhile is left
  /// removed.
  static func served(_ rows: HarmonyRows, _ served: ModelLoginServed) async throws {
    guard var record = try await rows.find(ModelLoginRecord.Key(owner: served.owner, login: served.login)) else { return }
    record.served = served.served
    record.servedUpdated = served.at
    try await rows.save(record)
  }

  /// Sets a login's usage; a login removed meanwhile is left removed.
  static func usage(_ rows: HarmonyRows, _ usage: ModelLoginUsage) async throws {
    guard var record = try await rows.find(ModelLoginRecord.Key(owner: usage.owner, login: usage.login)) else { return }
    if let windows = usage.windows {
      if record.provider == .claude {
        // Each response can report a different subset of the family's windows.
        let reported = Set(windows.map(\.name))
        let retained = (record.windows ?? []).filter {
          !reported.contains($0.name) && ($0.resets ?? usage.at) > usage.at
        }
        record.windows = (windows + retained).sorted { $0.name < $1.name }
        record.limited = nil
      } else {
        record.windows = windows
      }
      record.quotaUpdated = usage.at
    }
    if let limited = usage.limited { record.limited = limited }
    try await rows.save(record)
  }

  /// Writes a sign-in request's new state; one deleted meanwhile stays deleted.
  static func updateRequest(_ rows: HarmonyRows, _ record: ModelLoginRequestRecord) async throws {
    guard try await rows.find(record.key) != nil else { return }
    try await rows.save(record)
  }

  /// Records the login `provider` served a conversation with, replacing the
  /// provider's earlier one.
  static func recordConversationLogin(_ rows: HarmonyRows, _ entry: ConversationLoginRecord) async throws {
    let key = ConversationRecord.Key(owner: entry.owner, conversation: entry.conversation)
    guard var conversation = try await rows.find(key) else { return }
    guard conversation.login(for: entry.login.provider) != entry.login.login else { return }
    var logins = (conversation.logins ?? []).filter { $0.provider != entry.login.provider }
    logins.append(entry.login)
    conversation.logins = logins
    try await rows.save(conversation)
  }
}
