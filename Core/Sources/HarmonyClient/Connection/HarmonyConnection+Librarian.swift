import HarmonyCore

extension HarmonyConnection {
  /// One of the account's librarian asks, live: its state, and its answer
  /// once there is one (docs/DATA.md, Asking the librarian).
  public nonisolated func librarianAsk(_ ask: String) -> LiveQuery<LibrarianAskRecord?> {
    LiveQuery(connection: self, name: .librarianAsk, arguments: LibrarianAskTarget(ask: ask))
  }
}
