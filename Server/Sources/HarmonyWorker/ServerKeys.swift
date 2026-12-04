import Synchronization

/// The keys harmonyd holds for each ``ServerSecret``, as last read.
///
/// Everything that sends or checks a key asks here on every use, so a reload
/// (``ServerSecretsReload``) takes effect without a restart.
public final class ServerKeys: Sendable {
  private let lists: Mutex<[String: SecretKeys]>

  /// Keys by secret variable, such as `PARALLEL_API_KEY`.
  public init(_ lists: [String: SecretKeys] = [:]) {
    self.lists = Mutex(lists)
  }

  /// The keys of `secret`, newest first; empty when it has none.
  public func keys(of secret: ServerSecret) -> SecretKeys {
    lists.withLock { $0[secret.variable] ?? .none }
  }

  /// Replaces the keys of `secret`.
  func replace(_ secret: ServerSecret, with keys: SecretKeys) {
    lists.withLock { $0[secret.variable] = keys }
  }
}
