import Foundation

/// A Clerk instance's Frontend API, which issues its session tokens.
///
/// A publishable key (`pk_test_…` or `pk_live_…`) carries the Frontend API
/// host as base64url text ending in `$`, so the server needs only the key the
/// app already ships with.
public struct ClerkIssuer: Sendable, Hashable {
  /// `https://<frontend api>`, the value session tokens carry as `iss`.
  public let url: URL

  /// The issuer at `url`.
  public init(url: URL) {
    self.url = url
  }

  /// The issuer a publishable key names, or nil when `publishableKey` is not
  /// a Clerk publishable key.
  public init?(publishableKey: String) {
    guard let encoded = ["pk_test_", "pk_live_"].lazy
      .compactMap({ publishableKey.hasPrefix($0) ? publishableKey.dropFirst($0.count) : nil })
      .first,
      let decoded = Data(base64URLEncoded: String(encoded)),
      let host = String(data: decoded, encoding: .utf8),
      host.count > 1, host.hasSuffix("$"),
      let url = URL(string: "https://\(host.dropLast())")
    else { return nil }
    self.url = url
  }

  /// Where the instance publishes its signing keys.
  public var keySetURL: URL {
    url.appending(path: ".well-known/jwks.json")
  }

  /// The issuer as a token's `iss` claim spells it.
  var claim: String {
    url.absoluteString
  }
}
