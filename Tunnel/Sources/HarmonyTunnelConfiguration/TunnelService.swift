import Foundation

/// How each platform's service manager runs a standalone tunnel: a launchd
/// agent on macOS, a systemd user unit on Linux, a per-user scheduled task
/// on Windows (docs/apps Data, Tunnel). Each runs ``program`` with
/// ``standaloneFlag`` at sign-in and keeps it running.
///
/// The Mac app's own agent (`ai.sunday.harmony.tunnel`, in the app bundle)
/// is a different service; ``appLaunchdLabel`` names it so `harmony` can
/// stand it down when a standalone tunnel replaces it.
public struct TunnelService: Sendable, Equatable {
  /// The launchd label of a standalone tunnel.
  public static let launchdLabel = "im.alight.harmony.tunnel"
  /// The launchd label of the agent the Mac app registers.
  public static let appLaunchdLabel = "ai.sunday.harmony.tunnel"
  /// The systemd user unit of a standalone tunnel.
  public static let systemdUnit = "harmony-tunnel.service"
  /// The Windows scheduled task of a standalone tunnel.
  public static let windowsTask = "Harmony Tunnel"
  /// The argument that makes `harmony-tunnel` a standalone tunnel, signing
  /// in with ``TunnelSettings`` instead of the app's ``TunnelCredentials``.
  public static let standaloneFlag = "--standalone"

  /// What an installed tunnel signs in with.
  public enum SignIn: Sendable, Equatable {
    /// The computer's Alight Account (``TunnelSettings``).
    case alightAccount
    /// The device key the Mac app's tunnel had (``TunnelCredentials``).
    case deviceKey
  }

  /// The installed `harmony-tunnel`.
  public var program: URL
  public var signIn: SignIn

  public init(program: URL = Self.installedProgram, signIn: SignIn = .alightAccount) {
    self.program = program
    self.signIn = signIn
  }

  /// `bin/harmony-tunnel` (`.exe` on Windows) in ``HarmonySupport/harmony``.
  public static var installedProgram: URL {
    #if os(Windows)
      let name = "harmony-tunnel.exe"
    #else
      let name = "harmony-tunnel"
    #endif
    return HarmonySupport.harmony.appending(path: "bin", directoryHint: .isDirectory)
      .appending(path: name, directoryHint: .notDirectory)
  }

  /// The command line the service manager runs.
  public var arguments: [String] {
    [program.path(percentEncoded: false)] + (signIn == .alightAccount ? [Self.standaloneFlag] : [])
  }

  // MARK: - launchd

  /// `~/Library/LaunchAgents/<label>.plist`.
  public static var launchAgentFile: URL {
    URL.homeDirectory.appending(path: "Library/LaunchAgents", directoryHint: .isDirectory)
      .appending(path: launchdLabel + ".plist", directoryHint: .notDirectory)
  }

  /// The launch agent's property list: started at sign-in, restarted when
  /// it exits.
  public func launchAgent() throws -> Data {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    return try encoder.encode(LaunchAgent(label: Self.launchdLabel, programArguments: arguments))
  }

  private struct LaunchAgent: Encodable {
    var label: String
    var programArguments: [String]
    var runAtLoad = true
    var keepAlive = true
    /// The person waits for what goes through the tunnel: every model reply
    /// does. As `Background`, macOS would hold it back on a busy Mac.
    var processType = "Interactive"

    enum CodingKeys: String, CodingKey {
      case label = "Label"
      case programArguments = "ProgramArguments"
      case runAtLoad = "RunAtLoad"
      case keepAlive = "KeepAlive"
      case processType = "ProcessType"
    }
  }

  // MARK: - systemd

  /// `$XDG_CONFIG_HOME/systemd/user/<unit>`, `~/.config/…` without it.
  public static var systemdUnitFile: URL {
    let environment = ProcessInfo.processInfo.environment
    let config = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) }
      ?? URL.homeDirectory.appending(path: ".config", directoryHint: .isDirectory)
    return config.appending(path: "systemd/user", directoryHint: .isDirectory)
      .appending(path: systemdUnit, directoryHint: .notDirectory)
  }

  /// The systemd user unit: started with the person's session (or at boot
  /// with lingering on), restarted when it exits. Its output goes to the
  /// journal.
  public var systemdUnitText: String {
    let command = arguments.map(Self.systemdQuoted).joined(separator: " ")
    return """
      [Unit]
      Description=Harmony Tunnel
      Wants=network-online.target
      After=network-online.target

      [Service]
      ExecStart=\(command)
      Restart=always
      RestartSec=5

      [Install]
      WantedBy=default.target

      """
  }

  /// `value` as one systemd command-line word.
  static func systemdQuoted(_ value: String) -> String {
    let escaped = value.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("%", with: "%%")
    return "\"\(escaped)\""
  }

  // MARK: - Windows

  /// The command line of the scheduled task, as `schtasks /TR` takes it.
  public var windowsTaskCommand: String {
    (["\"\(program.path(percentEncoded: false))\""] + arguments.dropFirst()).joined(separator: " ")
  }
}
