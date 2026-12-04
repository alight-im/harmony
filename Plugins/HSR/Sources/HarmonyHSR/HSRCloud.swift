// HSR script SDK: the account's Cloud computer and the computer new
// conversations work on (docs/DATA.md, Where a conversation works).
extension HSR {
  /// The signed-in account's Cloud: its own ACS sandbox running the
  /// standalone Harmony Tunnel.
  public static var cloud: HSRCloud { HSRCloud() }
}

/// The Cloud computer as a script sees it.
public struct HSRCloudStatus: Codable, Sendable, Equatable {
  /// `none`, `starting`, `running`, `paused`, `deleting` or `failed`.
  public let state: String
  /// What the person last asked for (`running`, `paused`, `deleted`); nil
  /// before Cloud was first used.
  public let desired: String?
  /// The ACS sandbox id, once made.
  public let sandbox: String?
  /// Whether the Cloud's tunnel is online now.
  public let online: Bool
  /// Why the last change failed, if it did.
  public let error: String?

  /// Builds the host's answer.
  public init(state: String, desired: String?, sandbox: String?, online: Bool, error: String?) {
    self.state = state
    self.desired = desired
    self.sandbox = sandbox
    self.online = online
    self.error = error
  }
}

/// Requests sent over Harmony's HSR host ABI. The host chooses the account.
public enum HSRCloudAction: Codable, Sendable {
  /// Read the Cloud's state.
  case status
  /// Ask for the Cloud to be `running`, `paused` or `deleted`.
  case set(String)
  /// Read the computer new conversations made on this machine work on.
  case defaultComputer
  /// Pick it: a machine's id, machine id or name, or nil for Cloud.
  case use(String?)
}

/// Sees, starts, pauses and deletes the account's Cloud, and picks the
/// computer new conversations work on.
public struct HSRCloud: Sendable {
  /// The Cloud's state and whether its tunnel is online.
  public func status() throws -> HSRCloudStatus { try call(.status) }

  /// Makes the Cloud on first use, or resumes it when paused.
  public func start() throws { let _: Bool = try call(.set("running")) }

  /// Pauses the Cloud: it stops, keeping its folders, until the next tool
  /// call or start.
  public func pause() throws { let _: Bool = try call(.set("paused")) }

  /// Deletes the Cloud and everything in it.
  public func delete() throws { let _: Bool = try call(.set("deleted")) }

  /// The machine new conversations made on this computer work on, by id;
  /// nil for Cloud, the default until a machine is picked.
  public func defaultComputer() throws -> String? { try call(.defaultComputer) }

  /// Picks the computer new conversations made on this computer work on:
  /// a machine's id, machine id or name, or nil (or `cloud`) for Cloud.
  /// Answers the picked machine's id, nil for Cloud.
  @discardableResult
  public func use(_ computer: String?) throws -> String? { try call(.use(computer)) }

  private func call<T: Decodable>(_ action: HSRCloudAction) throws -> T {
    try HSRRemoteCall.call(plugin: "HSR", operation: "cloud.perform", request: action, as: T.self)
  }
}
