import HarmonyCore
import Observation

/// Where the next new conversation works when it is picked for that one chat:
/// set beside its composer and taken by its first message, whichever screen
/// sends it. Nil follows the account's preference (docs/DATA.md, Mounts).
@MainActor
@Observable
public final class NewChatPlace {
  public var choice: WorkPlaceChoice?

  public nonisolated init() {}
}
