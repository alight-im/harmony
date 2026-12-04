import ACSConfiguration
import Foundation
import HarmonyCore
import Logging
import Synchronization

/// The settings harmonyd follows while it runs, from its live config
/// `harmony` (docs: Live configuration; Harmony, Server settings).
///
/// Everything that uses a setting asks here on every use, so a change applies
/// without a restart. The config holds no secret and nothing about a person:
/// it is copied to every ACS region.
public final class ServerSettings: Sendable {
  /// Whether an Alight Account with no link gets a new account.
  public static let newAccounts = ConfigKey.flag(
    "accounts.allowNew", true, "Whether a person with no linked account gets a new one at sign-in.")
  /// How long a conversation is idle before it is archived; 0 archives none.
  /// Off by default, so a server that cannot read its config moves no one's
  /// conversations.
  public static let archiveAfter = ConfigKey.seconds(
    "conversations.archiveAfter", 0, in: 0...315_360_000,
    "How long a conversation is idle before it moves to cold storage; 0 turns this off.")
  /// The conversations a second copy is kept of, by id.
  public static let mirroredConversations = ConfigKey.list(
    "conversations.mirrored", [], "Ids of the conversations a second copy is kept of; empty for none.")
  /// The model of a conversation that chose none, as `service/model`.
  public static let defaultModel = ConfigKey.text(
    "models.default", "", maximumLength: 256, "The model used when none was chosen, as service/model; empty for none.")
  /// The ACS sandbox template new Cloud computers are made from.
  public static let cloudTemplate = ConfigKey.text(
    "cloud.template", "harmony-cloud", maximumLength: 128, "The sandbox template new Cloud computers are made from.")
  /// The lowest level logged.
  public static let logLevel = ConfigKey.logLevel("logging.level", .info, "The lowest level logged.")
  /// Levels of single subsystems, such as `harmony.sync=debug`.
  public static let subsystemLevels = ConfigKey.list(
    "logging.subsystemLevels", [], "Lowest levels of single subsystems, such as harmony.sync=debug.")

  /// The config, as registered with ACS. Raise `revision` with every change of its keys.
  public static func declaration() throws(ConfigRefusal) -> ConfigDeclaration {
    try ConfigDeclaration(
      name: "harmony", revision: 2,
      keys: [newAccounts, archiveAfter, mirroredConversations, defaultModel, cloudTemplate, logLevel, subsystemLevels])
  }

  /// The variables these settings were read from, and the key each is now.
  static let movedVariables: [(variable: String, key: String)] = [
    ("HARMONY_ALIGHT_NEW_ACCOUNTS", newAccounts.name),
    ("HARMONY_COLD_AFTER_SECONDS", archiveAfter.name),
    ("HARMONY_DEFAULT_MODEL", defaultModel.name),
    ("HARMONY_CLOUD_TEMPLATE", cloudTemplate.name),
    ("HARMONY_LOG_LEVEL", logLevel.name),
    ("HARMONY_LOG_LEVELS", subsystemLevels.name),
  ]

  private static let logger = Logger(label: "harmony.settings")
  private let values: Mutex<ConfigValues>

  public init(_ values: ConfigValues = ConfigValues(version: 0, raw: [:])) {
    self.values = Mutex(values)
  }

  /// Refuses a start whose environment still sets a moved setting: ignoring
  /// it could, for example, open sign-up that the operator had closed.
  public static func requireNoMovedVariables(in environment: [String: String]) throws(ServerSettingsError) {
    let set = movedVariables.filter { environment[$0.variable]?.isEmpty == false }
    guard set.isEmpty else { throw .moved(set.map { "\($0.variable) is now \($0.key)" }) }
  }

  /// Uses `new` from now on.
  public func apply(_ new: ConfigValues) {
    values.withLock { $0 = new }
  }

  private subscript<Value>(_ key: ConfigKey<Value>) -> Value { values.withLock { $0[key] } }

  public var allowsNewAccounts: Bool { self[Self.newAccounts] }
  public var archiveAfterMs: Int64 { self[Self.archiveAfter].components.seconds * 1_000 }
  public var mirroredConversationIDs: [String] { self[Self.mirroredConversations] }
  public var cloudTemplate: String { self[Self.cloudTemplate] }

  /// The default model; nil, with the reason logged, when the value names none.
  public var defaultRoute: ModelRoute? {
    let text = self[Self.defaultModel]
    guard !text.isEmpty else { return nil }
    let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
    guard parts.count == 2 else {
      Self.logger.error("\(Self.defaultModel.name) is not service/model, so there is no default model", metadata: ["value": "\(text)"])
      return nil
    }
    return ModelRoute(provider: parts[0], model: parts[1])
  }

  /// The lowest level logged, each subsystem's own, and the entries that name no level.
  public var logLevels: (level: ConfigLogLevel, subsystems: [String: ConfigLogLevel], ignored: [String]) {
    var subsystems: [String: ConfigLogLevel] = [:]
    var ignored: [String] = []
    for entry in self[Self.subsystemLevels] {
      let parts = entry.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      if parts.count == 2, let level = ConfigLogLevel(rawValue: parts[1].lowercased()) {
        subsystems[parts[0]] = level
      } else {
        ignored.append(entry)
      }
    }
    return (self[Self.logLevel], subsystems, ignored)
  }
}

/// Why harmonyd's settings stop its start.
public enum ServerSettingsError: Error, LocalizedError, Equatable {
  /// Each variable still set, and the config key it is now.
  case moved([String])

  public var errorDescription: String? {
    switch self {
    case .moved(let settings):
      """
      These settings are in the live config now: \(settings.joined(separator: ", ")). Set each with \
      `acs config set <key> <value> --config harmony`, then remove the variable.
      """
    }
  }
}
