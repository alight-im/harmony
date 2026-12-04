import Foundation
import HarmonyCore

extension HarmonyConnection {
  /// Invokes one command on a running browser and removes the exchanged records after delivery.
  public func browser(window: String, arguments: [String], conversation: String? = nil) async throws -> String {
    let now = Self.millisecondsNow()
    let request = try BrowserRequest(window: window, conversation: conversation, arguments: arguments, now: now)
    let inbox = BrowserRequest.inbox(window)
    try await saveAppData(request.message(at: now))
    let result: Result<AppDataRecord, any Error>
    do { result = .success(try await browserReply(request)) }
    catch { result = .failure(error) }
    try await deleteAppData(AppDataTarget(app: inbox, key: request.id))
    try await deleteAppData(AppDataTarget(app: request.reply, key: request.id))
    return try request.result(result.get())
  }

  private func browserReply(_ request: BrowserRequest) async throws -> AppDataRecord {
    let stream = appData(app: request.reply)
    return try await withThrowingTaskGroup(of: AppDataRecord.self) { group in
      group.addTask {
        for try await snapshot in stream where snapshot.isSynced {
          if let row = snapshot.value.first(where: { $0.dataKey == request.id }) { return row }
        }
        throw CancellationError()
      }
      group.addTask {
        try await Task.sleep(for: .seconds(120))
        throw BrowserFailure("The browser did not respond before the request expired.")
      }
      defer { group.cancelAll() }
      guard let result = try await group.next() else { throw CancellationError() }
      return result
    }
  }
}
