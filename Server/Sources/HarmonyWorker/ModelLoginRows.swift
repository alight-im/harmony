import HarmonyCore
import KwiftDB

/// The model-login rows the server's sign-in worker and request signing read
/// and write: reads from this instance's copy, writes through the worker's
/// mutations on the leader (docs/DATA.md, Model logins).
public struct ModelLoginRows: Sendable {
  private let server: SyncServer
  private let database: Database

  public init(server: SyncServer, database: Database) {
    self.server = server
    self.database = database
  }

  /// Sign-ins with work for the server: ones `starting`, and `open` ones the
  /// browser has come back to.
  public func waitingRequests() async throws -> [ModelLoginRequestRecord] {
    try await WorkerReads.read(database) { rows in
      try await rows.all(ModelLoginRequestRecord.self).filter {
        $0.state == .starting || ($0.state == .open && $0.code != nil)
      }
    }
  }

  /// `owner`'s logins with `provider`, in rotation order.
  public func logins(of owner: String, with provider: ModelLoginProvider) async throws -> [ModelLoginRecord] {
    try await WorkerReads.read(database) { rows in
      try await rows.all(ModelLoginRecord.self, where: [.equals("owner", owner)])
        .filter { $0.provider == provider }
        .sorted { ($0.order, $0.created) < ($1.order, $1.created) }
    }
  }

  /// One login, if it still exists.
  public func login(_ login: String, of owner: String) async throws -> ModelLoginRecord? {
    try await WorkerReads.read(database) { rows in try await rows.find(ModelLoginRecord.Key(owner: owner, login: login)) }
  }

  /// `owner`'s preferences, if saved.
  public func preferences(of owner: String) async throws -> PreferencesRecord? {
    try await WorkerReads.read(database) { rows in try await rows.find(PreferencesRecord.Key(owner: owner)) }
  }

  /// The Alight programs `owner`'s last verified token carried, if any.
  public func programs(of owner: String) async throws -> AccountProgramsRecord? {
    try await WorkerReads.read(database) { rows in try await rows.find(AccountProgramsRecord.Key(owner: owner)) }
  }

  /// One of `owner`'s conversations, if it exists.
  public func conversation(_ conversation: String, of owner: String) async throws -> ConversationRecord? {
    try await WorkerReads.read(database) { rows in
      try await rows.find(ConversationRecord.Key(owner: owner, conversation: conversation))
    }
  }

  /// The computer the requests of `scope` go through: its conversation's
  /// computer, Cloud when that is nil; nil for a scope with no conversation
  /// (docs/DATA.md, Model logins).
  public func computer(for scope: ModelLoginScope) async throws -> ModelLoginComputer? {
    guard let id = scope.conversation else { return nil }
    let owner = scope.owner
    return try await WorkerReads.read(database) { rows in
      guard let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id)) else {
        return nil
      }
      let devices = try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
      return ModelLoginComputer.of(conversation, devices: devices)
    }
  }

  /// Creates or replaces a login.
  public func save(_ login: ModelLoginRecord) async throws {
    try await server.call(.modelLoginSave, login)
  }

  /// Sets a login's usage.
  public func record(_ usage: ModelLoginUsage) async throws {
    try await server.call(.modelLoginUsage, usage)
  }

  /// Every login of every account, to list what each serves.
  public func allLogins() async throws -> [ModelLoginRecord] {
    try await WorkerReads.read(database) { rows in try await rows.all(ModelLoginRecord.self) }
  }

  /// Sets the models a login serves.
  public func record(_ served: ModelLoginServed) async throws {
    try await server.call(.modelLoginServed, served)
  }

  /// Writes a sign-in's new state.
  public func update(_ request: ModelLoginRequestRecord) async throws {
    try await server.call(.modelLoginRequestUpdate, request)
  }

  /// Records the login a provider served a conversation with.
  public func record(_ entry: ConversationLoginRecord) async throws {
    try await server.call(.conversationLogin, entry)
  }
}
