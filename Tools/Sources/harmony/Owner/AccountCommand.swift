import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony account plan|entitlement|enforce`: the owner's changes to the
/// owner account's standing (docs/CLI.md, Accounts; docs/DATA.md, Accounts).
/// The server refuses them for any other account.
struct AccountCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "account",
    abstract: "Change the owner account's plan, entitlements and limits (owner only).",
    discussion: "Read the standing with `harmony get account`.",
    subcommands: [Plan.self, Entitlement.self, Enforce.self]
  )

  struct Plan: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "plan", abstract: "Put the owner on a plan.")

    @Argument(help: "The plan's id, as `harmony get account` lists them.")
    var plan: String

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      let plan = plan
      try await connection.resolve().connect { try await $0.choosePlan(plan) }
      print("plan \(plan)")
    }
  }

  struct Entitlement: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "entitlement",
      abstract: "Force an entitlement on or off, or back to the plan."
    )

    @Argument(help: "The entitlement's full name, such as context_export.")
    var entitlement: String

    @Argument(help: "plan, on or off.")
    var setting: String

    @OptionGroup var connection: AccountConnectionOptions

    func validate() throws {
      guard AccountEntitlementChange.Setting(rawValue: setting) != nil else {
        throw ValidationError("the setting is plan, on or off")
      }
    }

    func run() async throws {
      guard let setting = AccountEntitlementChange.Setting(rawValue: setting) else {
        throw ValidationError("the setting is plan, on or off")
      }
      let change = AccountEntitlementChange(entitlement: entitlement, setting: setting)
      try await connection.resolve().connect { try await $0.changeEntitlement(change) }
      print("\(entitlement): \(setting.rawValue)")
    }
  }

  struct Enforce: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "enforce", abstract: "Whether the owner's own limits apply.")

    @Argument(help: "on or off.")
    var state: String

    @OptionGroup var connection: AccountConnectionOptions

    func validate() throws {
      guard ["on", "off"].contains(state) else { throw ValidationError("enforce takes on or off") }
    }

    func run() async throws {
      let enforce = state == "on"
      try await connection.resolve().connect { try await $0.setEnforcesLimits(enforce) }
      print("limits enforced: \(state)")
    }
  }
}
