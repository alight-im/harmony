import Foundation
import HarmonyTunnelConfiguration
import Testing

/// Each service manager's definition runs the installed program as a
/// standalone tunnel, whatever its path holds.
struct TunnelServiceTests {
  let service = TunnelService(program: URL(filePath: "/opt/My Tools/100% \"tunnel\"/harmony-tunnel"))

  @Test func launchAgentRunsTheProgramStandaloneAndKeepsItAlive() throws {
    let plist = try PropertyListSerialization.propertyList(from: service.launchAgent(), format: nil) as? [String: Any]
    #expect(plist?["ProgramArguments"] as? [String] == service.arguments)
    #expect(plist?["Label"] as? String == TunnelService.launchdLabel)
    #expect(plist?["KeepAlive"] as? Bool == true)
    #expect(plist?["ProcessType"] as? String == "Interactive")
    #expect(service.arguments.last == TunnelService.standaloneFlag)
  }

  @Test func aTunnelWithADeviceKeyRunsWithoutTheStandaloneFlag() throws {
    let keyed = TunnelService(program: service.program, signIn: .deviceKey)
    let plist = try PropertyListSerialization.propertyList(from: keyed.launchAgent(), format: nil) as? [String: Any]
    #expect(plist?["ProgramArguments"] as? [String] == [service.program.path(percentEncoded: false)])
    #expect(!keyed.systemdUnitText.contains(TunnelService.standaloneFlag))
    #expect(!keyed.windowsTaskCommand.contains(TunnelService.standaloneFlag))
    #expect(service.windowsTaskCommand.hasSuffix(" " + TunnelService.standaloneFlag))
  }

  @Test func systemdUnitQuotesTheProgramAsOneWord() throws {
    let exec = try #require(service.systemdUnitText.split(separator: "\n").first { $0.hasPrefix("ExecStart=") })
    // systemd's own unquoting: one double-quoted word with \\ and \" escapes,
    // and %% for a literal percent sign.
    var words: [String] = []
    var current = ""
    var quoted = false
    var escaped = false
    for character in exec.dropFirst("ExecStart=".count) {
      if escaped { current.append(character); escaped = false; continue }
      switch character {
      case "\\" where quoted: escaped = true
      case "\"": quoted.toggle()
      case " " where !quoted:
        if !current.isEmpty { words.append(current); current = "" }
      default: current.append(character)
      }
    }
    if !current.isEmpty { words.append(current) }
    #expect(words.map { $0.replacing("%%", with: "%") } == service.arguments)
  }
}
