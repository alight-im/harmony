#if !os(macOS) && !os(Linux)
import Foundation
import Logging

/// The `harmony-tunnel` agent where HSR's WebAssembly runtime is unavailable.
///
/// Work scripts and App plugin host processes run only where HSR has its
/// runtime (PLUGIN_ARCHITECTURE.md, Engine). This explicit boundary keeps the
/// tunnel target portable without pretending that such a platform can serve
/// Work calls.
public struct TunnelAgent: Sendable {
  let credentialsFile: URL
  let logger: Logger

  public init(credentialsFile: URL = TunnelCredentials.file, logger: Logger = Logger(label: "harmony.tunnel")) {
    self.credentialsFile = credentialsFile
    self.logger = logger
  }

  /// Fails loudly rather than dropping Work calls silently on a platform
  /// whose HSR runtime is absent.
  ///
  /// - Throws: ``TunnelAgentUnavailableError/unsupportedPlatform``.
  public func run() async throws {
    throw TunnelAgentUnavailableError.unsupportedPlatform
  }

  static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

/// Why the tunnel cannot run on this platform.
private enum TunnelAgentUnavailableError: Error, Sendable, LocalizedError {
  case unsupportedPlatform

  var errorDescription: String? {
    switch self {
    case .unsupportedPlatform:
      "The tunnel agent is unavailable on this platform because HSR's WebAssembly runtime is unavailable."
    }
  }
}
#endif
