import ArgumentParser

/// `harmony`: builds, deploys, inspects and drives Harmony (docs/CLI.md).
@main
struct HarmonyCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "harmony",
    abstract: "Build, deploy, inspect and drive Harmony.",
    discussion: """
      `harmony server …` acts on the production box over NetBird; `harmony local …` on a harmonyd \
      running on this computer for testing. Never stop or restart harmonyd in the foreground from \
      inside a harmonyd agent run.
      """,
    subcommands: [
      BotCommand.self, BrowserCommand.self, ServerCommand.self, AppCommand.self, LocalCommand.self, BuildCommand.self, InstallCommand.self, RecordCommand.self, GetCommand.self,
      RowsCommand.self, SendCommand.self, FollowCommand.self, StopCommand.self, RetryCommand.self, ReplayCommand.self,
      WaitCommand.self, SteerCommand.self, WorkCommand.self, TunnelCommand.self, CloudCommand.self, LoginsCommand.self, LoginCommand.self, LogoutCommand.self, FeedbackCommand.self, MemoryCommand.self, PublisherCommand.self, AccountCommand.self, AvatarCommand.self, LayoutCommand.self, ProjectCommand.self, UsageCommand.self,
    ]
  )
}
