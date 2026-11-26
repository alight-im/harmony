import Foundation

/// The server fields as typed, applied only when they make a valid endpoint,
/// so the connection does not restart on every keystroke.
struct ServerDraft: Equatable {
  var host: String
  var port: String
  var trustRoots: String

  /// The endpoint the draft names, or `nil` while the host or port is not valid.
  var endpoint: ServerEndpoint? {
    guard let port = Int(port.trimmingCharacters(in: .whitespaces)) else { return nil }
    let endpoint = ServerEndpoint(
      host: host.trimmingCharacters(in: .whitespaces), port: port,
      trustRoots: trustRoots.trimmingCharacters(in: .whitespaces).isEmpty ? nil : trustRoots)
    return endpoint.isValid ? endpoint : nil
  }
}
