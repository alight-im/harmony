import Foundation

/// `harmonyd`: built with SwiftPM, deployed by restarting it.
public struct ServerTarget: DeploymentTarget {
  private let workspace: HarmonyWorkspace
  private let configuration: BuildConfiguration
  private let supervisor: ServerSupervisor
  private let console: Console

  /// Creates the server target; `supervisor` runs the executable built in
  /// `configuration`.
  public init(
    workspace: HarmonyWorkspace, configuration: BuildConfiguration = .debug, supervisor: ServerSupervisor, console: Console
  ) {
    self.workspace = workspace
    self.configuration = configuration
    self.supervisor = supervisor
    self.console = console
  }

  public var target: BuildTarget { .server }

  public func checkAvailable() throws {}

  public func build() async throws {
    console("server: swift build -c \(configuration.rawValue)")
    try await ProcessRunner.stream(
      Command(executable: "swift", arguments: ["build", "-c", configuration.rawValue], directory: workspace.server),
      to: console
    )
  }

  public func install() async throws {
    try await supervisor.restart()
  }
}
