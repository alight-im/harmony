import Foundation
import Logging

/// Reads every ``ServerSecret`` from ACS again on a timer, so a key added or
/// removed with `harmony server secrets` takes effect without a restart.
///
/// A secret whose keys changed is logged with the old and new fingerprints.
/// A secret that cannot be read keeps the keys read before, and the log has
/// ACS's real error.
public struct ServerSecretsReload: Sendable {
  let reader: ACSSecretReader
  let keys: ServerKeys
  /// The time between reads.
  let interval: Duration
  let logger: Logger

  /// Reloads every `interval` until the task is cancelled.
  public func run() async {
    while true {
      do {
        try await Task.sleep(for: interval)
      } catch {
        // Only cancellation ends the sleep early: the server is stopping.
        return
      }
      await reload()
    }
  }

  /// Reads every secret once and replaces the keys that changed.
  func reload() async {
    for secret in ServerSecret.all {
      let before = keys.keys(of: secret)
      let value: ACSSecretValue
      do {
        value = try await reader.value(of: secret.name)
      } catch {
        logger.error(
          """
          could not reload ACS secret \(secret.name) (\(secret.variable)) from \(reader.baseURL.absoluteString); \
          keeping keys \(before.described)
          """,
          metadata: ["error": "\(error)"])
        continue
      }
      let after = ServerSecrets.keys(in: value)
      guard after != before else { continue }
      keys.replace(secret, with: after)
      logger.notice(
        "\(secret.variable) keys are now \(after.described) (were \(before.described)), from ACS secret \(secret.name)")
    }
  }
}
