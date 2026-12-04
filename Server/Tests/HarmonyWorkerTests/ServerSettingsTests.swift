import ACSConfiguration
import HarmonyCore
import Testing

@testable import HarmonyWorker

@Suite struct ServerSettingsTests {
  private func values(_ raw: [String: ConfigValue]) -> ConfigValues { ConfigValues(version: 2, raw: raw) }

  @Test func theConfigIsOneACSAccepts() throws {
    let declaration = try ServerSettings.declaration()
    #expect(declaration.name == "harmony")
    #expect(Set(declaration.schema.keys.map(\.name)) == Set(ServerSettings.movedVariables.map(\.key) + [ServerSettings.mirroredConversations.name]))
  }

  @Test func withoutValuesTheDefaultsApply() {
    let settings = ServerSettings()
    #expect(settings.allowsNewAccounts)
    #expect(settings.archiveAfterMs == 0)
    #expect(settings.mirroredConversationIDs.isEmpty)
    #expect(settings.defaultRoute == nil)
    #expect(settings.cloudTemplate == "harmony-cloud")
    #expect(settings.logLevels.level == .info)
  }

  @Test func aChangeAppliesToTheNextUse() {
    let settings = ServerSettings()
    settings.apply(values([
      "accounts.allowNew": .flag(false), "conversations.archiveAfter": .seconds(86_400),
      "models.default": .text("openRouter/z-ai/glm-5"), "cloud.template": .text("larger"),
    ]))
    #expect(!settings.allowsNewAccounts)
    #expect(settings.archiveAfterMs == 86_400_000)
    #expect(settings.defaultRoute == ModelRoute(provider: "openRouter", model: "z-ai/glm-5"))
    #expect(settings.cloudTemplate == "larger")
    settings.apply(values(["accounts.allowNew": .flag(true)]))
    #expect(settings.allowsNewAccounts)
  }

  @Test func aModelWithoutAServiceIsNoDefault() {
    #expect(ServerSettings(values(["models.default": .text("gpt-6-luna")])).defaultRoute == nil)
  }

  @Test func subsystemLevelsAreReadAndWrongOnesNamed() {
    let levels = ServerSettings(values([
      "logging.level": .logLevel(.warning),
      "logging.subsystemLevels": .list(["harmony.sync=debug", "harmony.model = Trace", "harmony.cloud", "a=loud"]),
    ])).logLevels
    #expect(levels.level == .warning)
    #expect(levels.subsystems == ["harmony.sync": .debug, "harmony.model": .trace])
    #expect(levels.ignored == ["harmony.cloud", "a=loud"])
  }

  @Test func aVariableThatMovedStopsTheStartAndNamesItsKey() throws {
    #expect(throws: ServerSettingsError.moved(["HARMONY_ALIGHT_NEW_ACCOUNTS is now accounts.allowNew"])) {
      try ServerSettings.requireNoMovedVariables(in: ["HARMONY_ALIGHT_NEW_ACCOUNTS": "off", "HARMONY_LOG_LEVEL": ""])
    }
    try ServerSettings.requireNoMovedVariables(in: ["HARMONY_HTTP_PORT": "3000"])
  }
}
