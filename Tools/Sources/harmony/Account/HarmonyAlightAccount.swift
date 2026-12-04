import ACSSDK
import AlightAccountSessions
import ArgumentParser
import Foundation

/// The computer's Alight Account sign-ins as `harmony` uses them (docs/apps
/// CLI, Sign-in): the shared ones in `~/.alight`, through
/// `AlightAccountSessions` with Harmony's client, so a sign-in made by any
/// Alight command-line tool works here too and each tool gets only its own
/// access tokens. Nothing here prints or logs a token.
enum HarmonyAlightAccount {
  /// The sessions for Harmony's client, in `~/.alight`.
  static func sessions() -> AlightAccountSessions { AlightAccountSessions(client: .harmony) }

  /// The account Harmony signs in as: `named` when given; else the computer's
  /// default account when it belongs to `deployment`; else the account in
  /// `deployment` signed in last. Nil when no account here belongs to it.
  ///
  /// - Throws: When `named` is not signed in here, or `~/.alight` does not read.
  static func select(_ named: String?, deployment: AlightDeployment) throws -> AlightStoredAccount? {
    let index = try sessions().index()
    if let named {
      guard let account = index.accounts.first(where: { $0.id == named }) else {
        throw AccountFailure.unknownAlightAccount(named)
      }
      return account
    }
    let candidates = index.accounts.filter { AlightDeployment(accountOrigin: $0.origin) == deployment }
    if let preferred = candidates.first(where: { $0.id == index.defaultAccount }) { return preferred }
    return candidates.max { $0.addedAt < $1.addedAt }
  }
}

extension AlightDeployment: @retroactive ExpressibleByArgument {}
