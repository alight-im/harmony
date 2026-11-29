import HarmonyClient
import ArgumentParser
import Foundation

/// How a command that acts on the account reaches the server and signs in
/// (docs/CLI.md, Sign-in): over sync, like the apps, with a temporary replica.
///
/// Each value comes from its flag, else its environment variable. With no
/// host or token at all, the command signs in like this computer's tunnel
/// agent, from its stored credentials, so an agent on a computer with the
/// tunnel on needs no flags.
struct AccountConnectionOptions: ParsableArguments {
  @Option(help: "The server's host name (or HARMONY_HOST).")
  var host: String?

  @Option(help: "The server's sync UDP port (or HARMONY_SYNC_PORT, default 4433).")
  var port: Int?

  @Option(help: "The account token to sign in with (or HARMONY_ACCOUNT_TOKEN); the tunnel agent's sign-in without one.")
  var token: String?

  @Option(help: "A PEM file of trusted roots for the server's certificate (or HARMONY_TLS_TRUST); the system roots without one.")
  var trustRoots: String?

  /// Resolves the options against the environment and the tunnel sign-in,
  /// failing when no way to sign in is left.
  func resolve() throws -> AccountServer {
    let environment = ProcessInfo.processInfo.environment
    let host = (host ?? environment["HARMONY_HOST"]).flatMap { $0.isEmpty ? nil : $0 }
    let token = (token ?? environment["HARMONY_ACCOUNT_TOKEN"]).flatMap { $0.isEmpty ? nil : $0 }
    let port = port ?? environment["HARMONY_SYNC_PORT"].flatMap { Int($0) }
    let roots = trustRoots ?? environment["HARMONY_TLS_TRUST"]
    if let token {
      guard let host else { throw ValidationError("pass --host or set HARMONY_HOST") }
      return AccountServer(host: host, port: port ?? 4433, credentials: token, trustRoots: roots)
    }
    guard let tunnel = try TunnelSignIn.stored() else { throw AccountFailure.noSignIn }
    return AccountServer(
      host: host ?? tunnel.host,
      port: port ?? tunnel.port,
      credentials: tunnel.credentials,
      trustRoots: roots ?? tunnel.trustRoots
    )
  }
}
