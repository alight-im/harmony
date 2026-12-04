import ArgumentParser

/// `harmony server …`: harmonyd on the production box (docs/CLI.md, Server
/// and box).
struct ServerCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "server",
    abstract: "harmonyd on the production box, over NetBird.",
    subcommands: [
      ServerStatusCommand.self, ServerLogsCommand.self, ServerDeployCommand.self, ServerRestartCommand.self,
      ServerStopCommand.self, ServerStartCommand.self, ServerRollbackCommand.self, ServerHealthCommand.self,
      ServerEnvCommand.self, ServerSecretsCommand.self, ServerDeviceLogsCommand.self,
    ],
    defaultSubcommand: ServerStatusCommand.self
  )
}
