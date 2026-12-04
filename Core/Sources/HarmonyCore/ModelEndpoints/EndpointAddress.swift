import Foundation

/// The base address of a custom endpoint, as the person added it
/// (docs/apps Data, Custom endpoints): `http` or `https`, a host, an optional
/// port and the path its API sits under.
///
/// Harmony asks an endpoint for two things only, `<base>/models` and
/// `<base>/chat/completions`, and ``permits(_:method:)`` is the whole rule of
/// what a computer may be asked to connect to for it.
public struct EndpointAddress: Sendable, Equatable, CustomStringConvertible {
  /// Why an address cannot be used.
  public enum Refusal: Error, Sendable, Equatable, LocalizedError {
    case unreadable
    case scheme
    case userInfo
    case query
    case path
    case host
    case blockedHost(String)

    public var errorDescription: String? {
      switch self {
      case .unreadable: "Enter the server's address, such as http://127.0.0.1:8080/v1."
      case .scheme: "The address must start with http:// or https://."
      case .userInfo: "Leave the user name and password out of the address: enter the key in its own field."
      case .query: "Leave the question mark, the # and what follows out of the address."
      case .path: "The address's path has characters or “..” steps that are not allowed."
      case .host: "The address has no usable host name."
      case .blockedHost(let host): "\(host) is a link-local or cloud metadata address, which Harmony never connects to."
      }
    }
  }

  /// `http` or `https`.
  public let scheme: String
  /// The host name or IP address, lowercased, without brackets.
  public let host: String
  /// The port, nil for the scheme's own.
  public let port: Int?
  /// The path under which the API sits, starting with `/`, never ending in one.
  public let path: String

  /// Reads an address a person typed. Without a scheme it is `http` for this
  /// computer and `https` for any other host, so that a key never leaves a
  /// computer unencrypted by omission; without a path the API is at `/v1`.
  public init(_ text: String) throws(Refusal) {
    var typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty, typed.count <= 2_000,
      !typed.unicodeScalars.contains(where: { $0.value <= 32 || $0.value == 127 || $0 == "\\" })
    else { throw .unreadable }
    if !typed.contains("://") {
      let local = ["localhost", "127.0.0.1", "[::1]"].contains { typed.lowercased().hasPrefix($0) }
      typed = (local ? "http://" : "https://") + typed
    }
    guard let parts = URLComponents(string: typed), let scheme = parts.scheme?.lowercased() else {
      throw .unreadable
    }
    guard scheme == "http" || scheme == "https" else { throw .scheme }
    guard parts.user == nil, parts.password == nil else { throw .userInfo }
    guard parts.query == nil, parts.fragment == nil else { throw .query }
    guard let host = Self.host(of: parts) else { throw .host }
    if BlockedAddress.blocks(host: host) { throw .blockedHost(host) }
    if let port = parts.port, !(1...65_535).contains(port) { throw .unreadable }
    var path = parts.percentEncodedPath
    while path.hasSuffix("/") { path.removeLast() }
    guard Self.isPlain(path: path) else { throw .path }
    self.scheme = scheme
    self.host = host
    self.port = parts.port == Self.usualPort(scheme) ? nil : parts.port
    self.path = path.isEmpty ? "/v1" : path
  }

  /// The address as stored and shown.
  public var description: String { origin + path }

  /// Scheme, host and port: where the computer connects.
  public var origin: String {
    let shown = host.contains(":") ? "[\(host)]" : host
    return "\(scheme)://\(shown)" + (port.map { ":\($0)" } ?? "")
  }

  /// The port the computer connects to.
  public var effectivePort: Int { port ?? Self.usualPort(scheme) }

  /// The list of models the endpoint serves.
  public var modelsURL: String { description + "/models" }
  /// Where a chat completion is asked for.
  public var completionsURL: String { description + "/chat/completions" }

  /// Whether a request with `method` for `url` is one Harmony makes of this
  /// endpoint: the same scheme, host and port, and exactly the model list or
  /// chat completions path under it. The path is compared as written, so no
  /// `..` step, encoded or not, names another place.
  public func permits(_ url: URL, method: String) -> Bool {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
      parts.scheme?.lowercased() == scheme, parts.user == nil, parts.password == nil,
      parts.query == nil, parts.fragment == nil, Self.host(of: parts) == host,
      (parts.port ?? Self.usualPort(scheme)) == effectivePort
    else { return false }
    let asked = parts.percentEncodedPath
    switch method.uppercased() {
    case "GET": return asked == path + "/models"
    case "POST": return asked == path + "/chat/completions"
    default: return false
    }
  }

  private static func usualPort(_ scheme: String) -> Int { scheme == "https" ? 443 : 80 }

  /// The host lowercased without the brackets of an IPv6 address; nil when
  /// it is empty, percent encoded or carries an interface name.
  private static func host(of parts: URLComponents) -> String? {
    guard var host = parts.host?.lowercased() else { return nil }
    if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
    let allowed = host.unicodeScalars.allSatisfy {
      ($0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0))) || "-._:".unicodeScalars.contains($0)
    }
    return host.isEmpty || !allowed ? nil : host
  }

  private static func isPlain(path: String) -> Bool {
    let lowered = path.lowercased()
    guard !lowered.contains("//"), !["%2e", "%2f", "%5c", "%00", "%25"].contains(where: lowered.contains) else {
      return false
    }
    return !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == "." || $0 == ".." }
  }
}
