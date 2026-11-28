import Foundation

/// The Amazon Cognito user pool behind Alight Account, the one account every
/// Alight app shares (infrastructure/alight-cloud-services/ACCOUNTS.md), and
/// the app clients whose tokens Harmony accepts.
public struct AlightAccountPool: Sendable, Hashable {
  /// `https://cognito-idp.<region>.amazonaws.com/<pool id>`, the value the
  /// pool's tokens carry as `iss`.
  public let issuer: URL
  /// The app clients (`client_id`) whose access tokens sign in.
  public let clientIDs: Set<String>
  /// The pool's AWS region, taken from the issuer's host.
  public let region: String
  /// The pool's user API, which answers `GetUser`.
  public let userAPI: URL

  /// The pool `issuer` names, accepting `clientIDs`; nil when `issuer` is not
  /// a Cognito user pool issuer or no client is given.
  public init?(issuer: String, clientIDs: some Sequence<String>) {
    let clients = Set(clientIDs.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    guard !clients.isEmpty,
      let url = URL(string: issuer), url.scheme == "https", let host = url.host(),
      host.hasPrefix("cognito-idp."), host.hasSuffix(".amazonaws.com"),
      url.pathComponents.count == 2, !issuer.hasSuffix("/")
    else { return nil }
    let region = String(host.dropFirst("cognito-idp.".count).dropLast(".amazonaws.com".count))
    guard !region.isEmpty, region.allSatisfy({ ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "-" }),
      let userAPI = URL(string: "https://\(host)/")
    else { return nil }
    self.issuer = url
    self.clientIDs = clients
    self.region = region
    self.userAPI = userAPI
  }

  /// Where the pool publishes its signing keys.
  public var keySetURL: URL {
    issuer.appending(path: ".well-known/jwks.json")
  }

  /// The issuer as a token's `iss` claim spells it.
  var claim: String {
    issuer.absoluteString
  }
}
