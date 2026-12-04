import Foundation

/// Signs sessions in with per-account tokens.
///
/// Each key of ACS secret `harmony-account-tokens` (`HARMONY_ACCOUNT_TOKENS`)
/// lists `token=account` pairs separated by commas, and a session may sign
/// in with a token from any of them, so the old and new tokens both work
/// while a token is rotated (``ServerSecret/accountTokens``). The keys are
/// read at each sign-in, so a reload takes effect at once. A session's
/// `hello` credentials are the token as text, and its identity is the
/// account. Apps sign in with Alight Account; fixed tokens serve development
/// and service clients.
public struct AccountTokens: Sendable {
  /// The shortest token accepted.
  static let minimumLength = 32
  private let keys: ServerKeys

  /// Tokens from `keys`, which must hold at least one, each line well formed.
  ///
  /// - Throws: ``ServerSecretsError/invalidKeys(variable:reason:)`` naming the
  ///   line by fingerprint, never by value.
  public init(keys: ServerKeys) throws {
    let list = keys.keys(of: .accountTokens)
    guard !list.isEmpty else { throw ServerSecretsError.noKeys(name: ServerSecret.accountTokens.name) }
    for line in list.keys where Self.pairs(in: line) == nil {
      throw ServerSecretsError.invalidKeys(
        variable: ServerSecret.accountTokens.variable,
        reason: """
          key \(SecretKeys.fingerprint(of: line)) must list token=account pairs, \
          tokens of \(Self.minimumLength)+ characters
          """)
    }
    self.keys = keys
  }

  /// The account `token` signs in as, or nil. The newest line that names the
  /// token wins; a line that is not well formed signs no one in.
  public func account(for token: String) -> String? {
    for line in keys.keys(of: .accountTokens).keys {
      if let account = Self.pairs(in: line)?.first(where: { $0.token == token })?.account { return account }
    }
    return nil
  }

  /// The `token=account` pairs of `line`, or nil when one is not well formed.
  static func pairs(in line: String) -> [(token: String, account: String)]? {
    var pairs: [(token: String, account: String)] = []
    for pair in line.split(separator: ",") {
      let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2, parts[0].count >= minimumLength, !parts[1].isEmpty else { return nil }
      pairs.append((parts[0], parts[1]))
    }
    return pairs.isEmpty ? nil : pairs
  }
}
