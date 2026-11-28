/// Which AWS operations destroy or cut off something: the generated API asks
/// `confirmed: true` for them and the AWS App's plugin refuses them without
/// it, so nothing destructive happens implicitly. AWS's models carry no such
/// flag, so the operation's verbs decide.
public enum AWSOperationSafety {
  /// Verbs that, first in an operation's name, make it destructive.
  public static let destructiveVerbs: Set<String> = [
    "delete", "terminate", "remove", "revoke", "deregister", "disable", "purge", "destroy", "drop", "abort",
    "reset", "detach", "disassociate", "unassign", "unlink", "erase", "wipe", "cancel", "reject", "deactivate",
    "unregister", "unsubscribe", "unshare", "untag", "release", "evict", "flush", "truncate",
  ]

  /// Words that make an operation destructive wherever they stand
  /// (`batch-delete-…`, `schedule-key-deletion`).
  public static let destructiveWords: Set<String> = ["delete", "deletion", "terminate", "purge", "destroy", "wipe", "erase"]

  /// Whether the CLI operation `cliOperation` (`terminate-instances`) is destructive.
  public static func isDestructive(cliOperation: String) -> Bool {
    let words = cliOperation.split(separator: "-").map(String.init)
    guard let first = words.first else { return false }
    return destructiveVerbs.contains(first) || words.contains(where: destructiveWords.contains)
  }
}
