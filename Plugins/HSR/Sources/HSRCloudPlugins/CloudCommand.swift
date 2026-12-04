#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One CLI process a cloud App's HSR plugin asks the host to run
/// (PLUGIN_ARCHITECTURE.md, Host processes): a fixed argument array, never a
/// shell string, bytes for standard input in place of anything secret, and
/// a bound on how long it may run.
public struct CloudCommand: Sendable, Equatable {
  /// The arguments after the executable's name.
  public var arguments: [String]
  /// Variables added to the process's environment; never credentials.
  public var environment: [String: String]
  /// Bytes for standard input, for bodies and values that must not show in
  /// the host's process list.
  public var input: Data?
  /// The longest the process may run before the host stops it.
  public var timeoutSeconds: Int64
  /// Hand `input` over as a private file whose path replaces
  /// `HSRProcessRequest.inputFilePlaceholder` in the arguments, for a tool
  /// that reads its input twice and so cannot read a pipe.
  public var inputAsFile: Bool
  /// Whether the run only reads, as `HSRProcessRequest.readOnly` says it.
  public var readOnly: Bool

  /// A command from its parts.
  public init(
    arguments: [String], environment: [String: String] = [:], input: Data? = nil, timeoutSeconds: Int64,
    inputAsFile: Bool = false, readOnly: Bool = false
  ) {
    self.arguments = arguments
    self.environment = environment
    self.input = input
    self.timeoutSeconds = timeoutSeconds
    self.inputAsFile = inputAsFile
    self.readOnly = readOnly
  }
}
