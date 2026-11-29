import HarmonyCore
import KwiftDB

/// The queries the `harmony` CLI inspects the account with (docs/CLI.md, Data).
extension HarmonyConnection {
  /// The caller's feedback reports, newest first, each with its resolution.
  public nonisolated func feedbackReports(
    _ query: FeedbackReportsQuery = FeedbackReportsQuery()
  ) -> LiveQuery<[FeedbackReportListing]> {
    LiveQuery(connection: self, name: .feedbackReports, arguments: query)
  }

  /// Raw rows of one of the caller's tables, without login tokens or key hashes.
  public nonisolated func rows(_ query: RowsQuery) -> LiveQuery<[Value]> {
    LiveQuery(connection: self, name: .rows, arguments: query)
  }
}
