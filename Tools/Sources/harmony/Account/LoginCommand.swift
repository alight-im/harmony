import ACSSDK
import AlightAccountOutsiderFramework
import AlightAccountSessions
import ArgumentParser
import Foundation

/// `harmony login`: signs this computer in with an Alight Account, kept in
/// `~/.alight` for every Alight command-line tool (docs/apps CLI, Sign-in).
///
/// A device sign-in: it prints an address and a code, the person approves
/// them in a browser on any device, and the command waits. No password is
/// typed here, and no token is ever printed.
struct LoginCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "login",
    abstract: "Sign this computer in with your Alight Account (kept in ~/.alight).",
    discussion: """
      Open the address it prints on any device, sign in and approve the code. Commands, the \
      standalone tunnel and every other Alight tool on this computer then sign in as that account.
      """
  )

  @Option(help: "The Alight environment to sign in to: production, staging, dev or test.")
  var alightEnvironment: AlightDeployment = .production

  @Option(help: "Sign in as your work account in this organization instead of your personal one.")
  var workOrganization: String?

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let sessions = HarmonyAlightAccount.sessions()
    let origin = alightEnvironment.issuer
    let device = ProcessInfo.processInfo.hostName
    let client = AlightSessionClient.harmony.rawValue
    let started = try await sessions.startDeviceSignIn(origin: origin, client: client, device: device)
    var lines = [
      "Open \(started.verificationComplete)",
      "and approve the code \(started.userCode) (it expires in \(started.expiresIn / 60) minutes).",
    ]
    if !output.json, let code = TerminalQRCode(started.verificationComplete) { lines.append(code.rendered) }
    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    let account = try await sessions.finishDeviceSignIn(
      started, origin: origin, client: client, device: device, workOrganization: workOrganization)
    let signedIn = SignedInAccount(account: account.id, origin: account.origin, device: account.device)
    try output.print(signedIn) { "signed in as \(account.id) at \(account.origin)" }
  }
}

/// `harmony logout`: signs an Alight Account out of this computer, for
/// every Alight tool here, and revokes its sign-in.
struct LogoutCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "logout",
    abstract: "Sign an Alight Account out of this computer (every Alight tool here, and the standalone tunnel)."
  )

  @Option(help: "The Alight account to sign out; the one Harmony signs in as without it.")
  var alightAccount: String?

  @Option(help: "The Alight environment of the account to sign out: production, staging, dev or test.")
  var alightEnvironment: AlightDeployment = .production

  func run() async throws {
    guard let account = try HarmonyAlightAccount.select(alightAccount, deployment: alightEnvironment) else {
      throw AccountFailure.noSignIn
    }
    try await HarmonyAlightAccount.sessions().signOut(account.id)
    print("signed out \(account.id)")
  }
}

/// What `harmony login` reports: the account, never a token.
struct SignedInAccount: Encodable, Sendable {
  var account: String
  var origin: String
  var device: String
}
