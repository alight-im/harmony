/// `harmony-tunnel-jobs`: one conversation's script calls (docs/DATA.md,
/// Background jobs).
public struct TunnelJobsTarget: Codable, Sendable, Equatable {
  public var conversation: String

  public init(conversation: String) { self.conversation = conversation }
}

/// `harmony-tunnel-job`: a script call by its job name, the first characters
/// of its id.
public struct TunnelJobTarget: Codable, Sendable, Equatable {
  public var job: String

  public init(job: String) { self.job = job }
}

/// `harmony-tunnel-job-stop`: stops one of the caller's calls.
public struct TunnelJobStop: Codable, Sendable, Equatable {
  public var call: String
  public var at: Int64

  public init(call: String, at: Int64) {
    self.call = call
    self.at = at
  }
}
