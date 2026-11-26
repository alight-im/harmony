import Foundation
import HarmonyManagement
import Testing

@Suite("Environment settings")
struct EnvironmentSettingsTests {
  @Test func parsesKeysValuesCommentsAndWhitespace() {
    let settings = EnvironmentSettings(
      parsing: """
        # a comment
        HARMONY_HTTP_PORT = 3100
        EMPTY=
        URL=https://a.example/?x=1&y=2

        not a setting
        =novalue
        """)
    #expect(settings.values == ["HARMONY_HTTP_PORT": "3100", "EMPTY": "", "URL": "https://a.example/?x=1&y=2"])
  }

  @Test func serializesSortedOneLineEach() {
    let settings = EnvironmentSettings(values: ["B": "2", "A": "1"])
    #expect(settings.serialized == "A=1\nB=2\n")
    #expect(EnvironmentSettings().serialized == "")
  }

  @Test func detectsSecrets() {
    #expect(EnvironmentSettings.isSecret("HARMONY_REPLICATION_SECRET"))
    #expect(EnvironmentSettings.isSecret("HARMONY_ACCOUNT_TOKENS"))
    #expect(EnvironmentSettings.isSecret("CLERK_PUBLISHABLE_KEY"))
    #expect(EnvironmentSettings.isSecret("DB_PASSWORD"))
    #expect(!EnvironmentSettings.isSecret("HARMONY_HTTP_PORT"))
  }

  @Test func masksValues() {
    #expect(EnvironmentSettings.masked("short") == "****")
    #expect(EnvironmentSettings.masked("12345678") == "****")
    #expect(EnvironmentSettings.masked("pk_test_abcdef") == "pk…ef")
    #expect(EnvironmentSettings.display("pk_test_abcdef", for: "CLERK_PUBLISHABLE_KEY") == "pk…ef")
    #expect(EnvironmentSettings.display("pk_test_abcdef", for: "NAME") == "pk_test_abcdef")
  }

  @Test func validatesNames() {
    #expect(EnvironmentSettings.isValidName("HARMONY_X"))
    #expect(!EnvironmentSettings.isValidName(""))
    #expect(!EnvironmentSettings.isValidName("A=B"))
    #expect(!EnvironmentSettings.isValidName("A B"))
    #expect(!EnvironmentSettings.isValidName("#A"))
  }
}
