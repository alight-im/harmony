import ACSSDK
import AlightAccountSessions
import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyTunnelConfiguration

/// How a command that acts on the account reaches the server and signs in
/// (docs/apps CLI, Sign-in): over sync, like the apps, with a temporary
/// replica.
///
/// Each value comes from its flag, else its environment variable. The
/// sign-in is, in order: an account token; the computer's Alight Account in
/// `~/.alight` (the standalone tunnel's account when one is installed); the
/// Mac app's tunnel device. The server is the flag's, else the standalone
/// tunnel's or the app tunnel's, else Harmony's public server.
struct AccountConnectionOptions: ParsableArguments {
  @Option(help: "The server's host name (or HARMONY_HOST).")
  var host: String?

  @Option(help: "The server's sync UDP port (or HARMONY_SYNC_PORT, default 4433).")
  var port: Int?

  @Option(help: "The account token to sign in with (or HARMONY_ACCOUNT_TOKEN); the computer's Alight Account without one.")
  var token: String?

  @Option(help: "The Alight account in ~/.alight to sign in as (or HARMONY_ALIGHT_ACCOUNT).")
  var alightAccount: String?

  @Option(help: "The Alight environment the server trusts (or HARMONY_ALIGHT_ENVIRONMENT): production, staging, dev or test; production by default.")
  var alightEnvironment: AlightDeployment?

  @Option(help: "A PEM file of trusted roots for the server's certificate (or HARMONY_TLS_TRUST); the system roots without one.")
  var trustRoots: String?

  /// The Alight environment to choose an account from.
  var deployment: AlightDeployment {
    get throws {
      if let alightEnvironment { return alightEnvironment }
      guard let named = ProcessInfo.processInfo.environment["HARMONY_ALIGHT_ENVIRONMENT"], !named.isEmpty else {
        return .production
      }
      guard let deployment = AlightDeployment(rawValue: named) else {
        throw ValidationError("HARMONY_ALIGHT_ENVIRONMENT must be production, staging, dev or test")
      }
      return deployment
    }
  }

  /// The Alight account named by the flag or the environment, if any.
  var namedAlightAccount: String? {
    (alightAccount ?? ProcessInfo.processInfo.environment["HARMONY_ALIGHT_ACCOUNT"]).flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Resolves the options against the environment, `~/.alight` and the
  /// computer's tunnel, failing when no way to sign in is left.
  func resolve() throws -> AccountServer {
    let environment = ProcessInfo.processInfo.environment
    let host = (host ?? environment["HARMONY_HOST"]).flatMap { $0.isEmpty ? nil : $0 }
    let token = (token ?? environment["HARMONY_ACCOUNT_TOKEN"]).flatMap { $0.isEmpty ? nil : $0 }
    let port = port ?? environment["HARMONY_SYNC_PORT"].flatMap { Int($0) }
    let roots = trustRoots ?? environment["HARMONY_TLS_TRUST"]
    if let token {
      guard let host else { throw ValidationError("pass --host or set HARMONY_HOST") }
      return AccountServer(host: host, port: port ?? HarmonyServerAddress.standardPort, signIn: { token }, trustRoots: roots)
    }
    let standalone = try TunnelSettings.stored()
    let app = try appTunnel()
    if let account = try HarmonyAlightAccount.select(namedAlightAccount ?? standalone?.account, deployment: deployment) {
      let sessions = HarmonyAlightAccount.sessions()
      let id = account.id
      return AccountServer(
        host: host
          ?? standalone?.host ?? app?.host ?? HarmonyServerAddress.syncHost(for: HarmonyServerAddress.standardHost),
        port: port ?? standalone?.port ?? app?.port ?? HarmonyServerAddress.standardPort,
        signIn: { try await sessions.accessToken(account: id) },
        trustRoots: roots ?? standalone?.trustRoots ?? app?.trustRoots)
    }
    guard let app else { throw AccountFailure.noSignIn }
    let credentials = app.signIn
    return AccountServer(
      host: host ?? app.host, port: port ?? app.port, signIn: { credentials }, trustRoots: roots ?? app.trustRoots)
  }

  /// The Mac app's tunnel sign-in, when this computer's app has the tunnel on.
  private func appTunnel() throws -> TunnelCredentials? {
    do {
      return try TunnelCredentials.stored()
    } catch {
      throw AccountFailure.unreadableTunnelSignIn(TunnelCredentials.file.path(percentEncoded: false), "\(error)")
    }
  }
}
