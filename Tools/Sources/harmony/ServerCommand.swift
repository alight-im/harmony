import ArgumentParser

/// `harmony server …`: production harmonyd (Harmony CLI spec, Server).
/// `secrets` acts on ACS Secrets; the other commands reach a box over ssh,
/// and the Lightsail box they were written for no longer exists: production
/// harmonyd runs on ACS as `harmony-eu`.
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
