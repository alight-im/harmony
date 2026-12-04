import ACSSDK
import AlightAccountOutsiderFramework
import AlightAccountSessions
import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony server secrets …`: the API keys and tokens harmonyd reads from
/// ACS Secrets (docs/CLI.md, Server and box). Each secret holds a list of
/// keys, newest first, so a key can be rotated: add the new one, wait for
/// harmonyd to reload, then remove the old one by its fingerprint. A key is
/// read from standard input, shown only by fingerprint and never printed.
///
/// It acts on the control plane in `ACS_ADDRESS` (default: the production
/// entry point) as the computer's Alight Account in `~/.alight` of that
/// environment, or with the ACS key in `ACS_TOKEN` when it is set, the
/// variables the `acs` command line reads too.
struct ServerSecretsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "secrets",
    abstract: "List, add or remove harmonyd's API keys and tokens in ACS Secrets (shown by fingerprint only).",
    subcommands: [List.self, Add.self, Remove.self],
    defaultSubcommand: List.self
  )

  /// Where the ACS control plane is and who acts on it.
  struct Connection: ParsableArguments {
    @Option(help: "The ACS control plane (default: ACS_ADDRESS, else the production entry point).")
    var address: String?

    /// The store on the chosen control plane, as the key in `ACS_TOKEN` or
    /// the computer's Alight Account.
    func store() throws -> HarmonySecretStore {
      let environment = ProcessInfo.processInfo.environment
      let address = address ?? environment["ACS_ADDRESS"] ?? HarmonySecretStore.defaultAddress
      if let token = environment["ACS_TOKEN"], !token.isEmpty {
        return try HarmonySecretStore.connect(address: address, token: token)
      }
      guard let endpoint = URL(string: address), let deployment = AlightDeployment(controlOrigin: address),
        let account = try HarmonyAlightAccount.select(nil, deployment: deployment)
      else { throw HarmonySecretError.missingToken }
      let sessions = AlightAccountSessions(client: .acs)
      let id = account.id
      return try HarmonySecretStore.connect(address: address) {
        try await sessions.cloudSession(for: id, at: endpoint).token
      }
    }
  }

  struct List: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List harmonyd's secrets with their keys' fingerprints, newest first.")

    @OptionGroup var connection: Connection
    @OptionGroup var output: OutputOptions

    func run() async throws {
      let statuses = try await connection.store().list()
      try output.print(statuses) { statuses.map(\.line).joined(separator: "\n") }
    }
  }

  struct Add: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Add the key on standard input first in a secret's list.",
      aliases: ["set"])

    @Argument(help: "The secret, by variable or ACS name, such as PARALLEL_API_KEY.")
    var name: String

    @OptionGroup var connection: Connection

    func run() async throws {
      let secret = try HarmonySecret.named(name)
      guard let key = readLine(strippingNewline: true), !key.isEmpty else {
        throw ValidationError(
          "Give the key on standard input, for example: pbpaste | harmony server secrets add \(secret.variable)")
      }
      let written = try await connection.store().add(secret, key: key)
      Console.standard(
        """
        added key \(HarmonySecretKeys.fingerprint(of: key.trimmingCharacters(in: .whitespaces))) to \(secret.name); \
        keys now \(written.keys.joined(separator: " ")) (version \(written.version.map(String.init) ?? "?")); \
        \(secret.takesEffect)
        """)
    }
  }

  struct Remove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Remove a key from a secret's list by its fingerprint.")

    @Argument(help: "The secret, by variable or ACS name.")
    var name: String

    @Argument(help: "The key's fingerprint, as `harmony server secrets list` shows it.")
    var fingerprint: String

    @Flag(help: "Delete the secret when this is its last key.")
    var deleteSecret = false

    @OptionGroup var connection: Connection

    func run() async throws {
      let secret = try HarmonySecret.named(name)
      let left = try await connection.store().remove(secret, fingerprint: fingerprint, deletingSecret: deleteSecret)
      let what =
        left.state == .notSet
        ? "deleted \(secret.name), its last key"
        : "keys now \(left.keys.joined(separator: " ")) (version \(left.version.map(String.init) ?? "?"))"
      Console.standard("removed key \(fingerprint.lowercased()) from \(secret.name); \(what); \(secret.takesEffect)")
    }
  }
}
