/// What the person wants of their Cloud computer (docs/DATA.md, Where a
/// conversation works).
public enum CloudComputerDesire: String, Codable, Sendable, CaseIterable {
  /// Made when missing and running.
  case running
  /// Paused: stopped with its folders kept in `/data`; the next tool call or
  /// start resumes it.
  case paused
  /// Deleted with everything in it.
  case deleted
}

/// Where the account's Cloud computer is, as the server last left it.
public enum CloudComputerState: String, Codable, Sendable, CaseIterable {
  /// No sandbox exists.
  case none
  /// The sandbox is being made or resumed.
  case starting
  case running
  case paused
  /// The sandbox is being deleted.
  case deleting
  /// The last change failed; `error` says why.
  case failed
}

/// One row of the `cloud_computers` table: the account's Cloud, its own ACS
/// Sandbox from the `harmony-cloud` template, running the standalone Harmony
/// Tunnel (docs/DATA.md, Where a conversation works).
///
/// The person sets `desired` with `harmony-cloud-set`; the server's Cloud
/// worker makes the sandbox match and writes `state`, `sandbox` and `error`.
public struct CloudComputerRecord: Codable, Sendable, Equatable {
  /// `work` while the server has a change to make; `settled` once `state`
  /// matches `desired`. The worker's queue reads only `work` rows.
  public static let pendingWork = "pending"
  public static let settledWork = "settled"

  public var owner: String
  public var desired: CloudComputerDesire
  public var state: CloudComputerState
  /// The ACS sandbox id, once made.
  public var sandbox: String?
  /// Why the last change failed; nil otherwise.
  public var error: String?
  /// ``pendingWork`` or ``settledWork``.
  public var work: String
  public var updated: Int64

  public init(
    owner: String, desired: CloudComputerDesire, state: CloudComputerState = .none, sandbox: String? = nil,
    error: String? = nil, work: String = CloudComputerRecord.pendingWork, updated: Int64
  ) {
    self.owner = owner
    self.desired = desired
    self.state = state
    self.sandbox = sandbox
    self.error = error
    self.work = work
    self.updated = updated
  }

  /// Whether `state` is what `desired` asks for.
  public var isSettled: Bool {
    switch desired {
    case .running: state == .running
    case .paused: state == .paused || state == .none
    case .deleted: state == .none
    }
  }
}
