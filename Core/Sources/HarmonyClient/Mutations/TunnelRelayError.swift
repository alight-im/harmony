import Foundation

/// Why a call forwarded to another machine has no answer.
public enum TunnelRelayError: Error, Sendable, LocalizedError {
  /// The machine did not finish the call in time, cancelled it, or answered
  /// what is not an HSR answer.
  case noAnswer(String)

  public var errorDescription: String? {
    switch self {
    case .noAnswer(let machine): "\(machine) did not answer."
    }
  }
}
