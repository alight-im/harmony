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

  /// Verbs that, first in an operation's name, make it one that only reads.
  public static let readingVerbs: Set<String> = [
    "describe", "get", "list", "head", "lookup", "search", "query", "scan", "select", "filter", "count", "wait",
  ]

  /// Words that keep an operation from being marked: its answer signs
  /// someone in (`get-session-token`, `get-login-password`).
  public static let credentialWords: Set<String> = [
    "credential", "credentials", "token", "password",
  ]

  /// Endings which do the same: `get-secret-value`, `get-compute-access`,
  /// and the API keys themselves, which `list-api-keys` answers.
  static let credentialEndings = ["-secret-value", "-access", "-access-details", "-password-data", "-api-key", "-api-keys"]

  /// Reads left unmarked because their answer holds a password, a key, an
  /// address that signs someone in, or a program's environment or a
  /// machine's start-up script, where such things are kept.
  static let answersSecrets: Set<String> = [
    "lambda list-functions", "lambda list-versions-by-function", "lambda get-function",
    "lambda get-function-configuration", "ecs describe-task-definition", "batch describe-job-definitions",
    "batch describe-jobs", "codebuild batch-get-projects", "codebuild batch-get-builds", "amplify get-app",
    "amplify list-apps", "amplify get-branch", "amplify list-branches", "apprunner describe-service",
    "elasticbeanstalk describe-configuration-settings", "sagemaker describe-training-job", "glue get-connection",
    "glue get-connections", "lightsail get-container-services", "ec2 describe-instance-attribute",
    "ec2 describe-launch-template-versions", "ec2 get-launch-template-data",
    "autoscaling describe-launch-configurations", "cognito-idp describe-user-pool-client",
    "cognito-idp describe-identity-provider", "cognito-idp get-identity-provider-by-identifier",
    "kinesis-video-signaling get-ice-server-config", "quicksight get-dashboard-embed-url",
    "quicksight get-session-embed-url",
  ]

  /// Reads that name a credential and answer none.
  static let answersNoSecret: Set<String> = ["get-credential-report", "get-account-password-policy"]

  /// CLI commands that are not an AWS service: they read or write the
  /// computer's own sign-in.
  private static let localCommands: Set<String> = ["configure", "sso", "login", "logout", "signin"]

  /// Whether `aws <service> <command…>` only reads and answers no password,
  /// key or token. AWS's own read-only access leaves secret values out too.
  /// An operation of no known verb is not marked.
  public static func isReadOnly(service: String, command: [String]) -> Bool {
    guard !localCommands.contains(service), let operation = command.first else { return false }
    var words = operation.split(separator: "-").map(String.init)
    if let first = words.first, ["batch", "transact"].contains(first) { words.removeFirst() }
    guard let verb = words.first, readingVerbs.contains(verb), !isDestructive(cliOperation: operation) else { return false }
    guard !answersSecrets.contains("\(service) \(operation)") else { return false }
    if answersNoSecret.contains(operation) { return true }
    let signsIn = verb == "get" && words.contains(where: credentialWords.contains)
    return !signsIn && !credentialEndings.contains(where: operation.hasSuffix)
  }
}
