import Foundation

/// Signs sessions in with per-account tokens.
///
/// `HARMONY_ACCOUNT_TOKENS` lists `token=account` pairs separated by commas.
/// A session's `hello` credentials are the token as text, and its identity is
/// the account. Apps sign in with Clerk (`SignIn`); fixed tokens serve
/// development and service clients.
struct AccountTokens: Sendable {
  private let accounts: [String: String]

  init(_ list: String) throws {
    var accounts: [String: String] = [:]
    for pair in list.split(separator: ",") {
      let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2, parts[0].count >= 32, !parts[1].isEmpty else {
        throw ConfigurationError.invalid("HARMONY_ACCOUNT_TOKENS (tokens need 32+ characters)")
      }
      accounts[parts[0]] = parts[1]
    }
    guard !accounts.isEmpty else { throw ConfigurationError.missing("HARMONY_ACCOUNT_TOKENS") }
    self.accounts = accounts
  }

  /// The account `token` signs in as, or nil.
  func account(for token: String) -> String? {
    accounts[token]
  }
}
