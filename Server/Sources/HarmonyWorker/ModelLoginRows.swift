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

  /// The computer whose logins serve `provider`'s requests for `scope`, and
  /// whose tunnel they leave through (docs/DATA.md, Model logins; Model
  /// requests through the tunnel): the conversation's machine; Cloud when it
  /// holds a login of the provider and this server makes Cloud computers;
  /// else the machine ``ModelLoginSender`` chooses among those that hold
  /// one. A scope with no conversation goes through each login's holder.
  public func route(
    for scope: ModelLoginScope, provider: ModelLoginProvider, logins: [ModelLoginRecord], offersCloud: Bool,
    now: Int64
  ) async throws -> ModelLoginRoute {
    guard let id = scope.conversation else { return .through(nil) }
    let owner = scope.owner
    let read: (ConversationRecord, [TunnelDeviceRecord])? = try await WorkerReads.read(database) { rows in
      guard let conversation = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id)) else {
        return nil
      }
      return (conversation, try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)]))
    }
    guard let (conversation, devices) = read else { return .through(nil) }
    return ModelLoginRoute.of(
      conversation, provider: provider, logins: logins, devices: devices, offersCloud: offersCloud, now: now)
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
