import Foundation

/// Everything a command needs, wired together for this machine.
public struct HarmonyTool: Sendable {
  /// `~/.harmony`.
  public let directories: HarmonyDirectories
  /// The source checkout.
  public let workspace: HarmonyWorkspace
  /// Where messages go.
  public let console: Console
  private let control: any ProcessControlling

  /// Creates the tool; the defaults are the real machine.
  public init(
    directories: HarmonyDirectories = .standard(),
    workspace: HarmonyWorkspace = .locate(),
    console: Console = .standard,
    control: any ProcessControlling = PlatformProcessControl.current
  ) {
    self.directories = directories
    self.workspace = workspace
    self.console = console
    self.control = control
  }

  /// The saved settings.
  public var store: EnvironmentStore { EnvironmentStore(url: directories.environmentFile) }

  /// The harmonyd supervisor, running the server executable built last.
  public var supervisor: ServerSupervisor {
    get throws { supervisor(executable: try workspace.latestServerExecutable) }
  }

  private func supervisor(executable: URL) -> ServerSupervisor {
    ServerSupervisor(directories: directories, executable: executable, control: control, console: console)
  }

  /// The current status of harmonyd.
  public func status() async throws -> ServerStatus {
    ServerStatus.gather(
      state: try await supervisor.state(),
      settings: try store.load(),
      log: directories.serverLog,
      commit: try await GitRevision.current(in: workspace.root)
    )
  }
}
