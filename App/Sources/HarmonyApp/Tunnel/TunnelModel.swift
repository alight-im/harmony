import Observation

/// What the pairing sheet knows about the tunnel.
///
/// Stub: how a computer reaches the server for Work (the tunnel's transport,
/// its devices and pairing codes) is not decided in docs/DATA.md, and the data
/// model has no tunnel tables, so there is nothing to pair with yet and no
/// computer but the server.
@MainActor
@Observable
final class TunnelModel {
  /// Shown in place of the pairing controls' results while the tunnel is undecided.
  static let unavailable = "Pairing a computer isn't available yet."

  /// The last failure to show under the pairing controls.
  var errorMessage: String? = TunnelModel.unavailable
}
