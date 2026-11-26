/// How long `stop` waits at each step.
public struct StopPolicy: Sendable, Equatable {
  /// With `--force`, how long a graceful shutdown gets before SIGKILL.
  public var gracePeriod: Duration = .seconds(10)
  /// After SIGKILL, how long to wait for the process to vanish.
  public var killTimeout: Duration = .seconds(5)
  /// How often liveness is checked.
  public var pollInterval: Duration = .milliseconds(200)
  /// Without `--force`, when to say that harmonyd is finishing active runs.
  public var announceAfter: Duration = .seconds(3)

  /// The defaults.
  public init() {}
}
