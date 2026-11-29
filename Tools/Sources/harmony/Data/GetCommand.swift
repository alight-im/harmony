import Foundation
import ArgumentParser

/// `harmony get …` (also `harmony list …`): read-only views of the account's
/// data, through a temporary replica signed in over sync (docs/CLI.md, Data).
struct GetCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "get",
    abstract: "Read the account's data.",
    discussion: """
      Signs in over sync like the apps: with --host/--token, HARMONY_HOST and HARMONY_ACCOUNT_TOKEN, \
      or, with neither, as this computer's tunnel agent. `<conv>` is a conversation id, the start of \
      one, or a fragment of its title.
      """,
    subcommands: [
      GetConversationsCommand.self, GetConversationCommand.self, GetMessagesCommand.self, GetModelsCommand.self,
      GetLoginsCommand.self, GetAccountCommand.self, GetTunnelCommand.self, GetMemoryCommand.self,
      GetSearchCommand.self, GetArtifactsCommand.self, GetPagesCommand.self, GetPreferencesCommand.self,
      GetFeedbackCommand.self,
    ],
    aliases: ["list"]
  )
}
