import AI
import Foundation
import HarmonyCore
import HarmonyWorker
import Logging

/// Asks every login which models it serves, when the server starts and every
/// hour after, and keeps each answer on its login (docs/DATA.md, Model
/// logins, served models).
///
/// Each login is listed with its own credentials: the request runs in a
/// ``ModelLoginScope`` pinned to that login. A list that cannot be fetched
/// keeps the login's last list, and the error is logged with its text.
struct ServedModelsRefresher: Sendable {
  /// How long between two rounds.
  static let interval = Duration.seconds(3_600)

  let gateway: Gateway
  let rows: ModelLoginRows
  var now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
  private let logger = Logger(label: "harmony.served-models")

  init(gateway: Gateway, rows: ModelLoginRows) {
    self.gateway = gateway
    self.rows = rows
  }

  /// Lists every login now and every hour until cancelled.
  func run() async {
    while true {
      await refreshAll()
      do { try await Task.sleep(for: Self.interval) } catch is CancellationError {
        // The server is stopping; the next start lists again.
        return
      } catch {
        logger.error("served models wait failed", metadata: ["error": "\(error)"])
        return
      }
    }
  }

  /// Lists every login once.
  func refreshAll() async {
    let logins: [ModelLoginRecord]
    do { logins = try await rows.allLogins() } catch {
      logger.error("reading model logins failed", metadata: ["error": "\(error)"])
      return
    }
    await withDiscardingTaskGroup { group in
      for login in logins {
        group.addTask { await refresh(login) }
      }
    }
  }

  /// Lists one login and saves what it serves.
  private func refresh(_ login: ModelLoginRecord) async {
    let scope = ModelLoginScope(owner: login.owner, login: login.login)
    let outcome = await ModelLoginScope.$current.withValue(scope) {
      await gateway.listModels(of: login.provider.service)
    }
    let metadata: Logger.Metadata = [
      "owner": "\(login.owner)", "login": "\(login.login)", "provider": "\(login.provider.rawValue)",
    ]
    switch outcome {
    case nil:
      logger.error("no backend can list this provider's models", metadata: metadata)
    case .failure(let error)?:
      var failed = metadata
      failed["error"] = "\(error)"
      logger.error("listing a login's models failed; keeping its last list", metadata: failed)
    case .success(let listed)?:
      let served = listed.map(\.id).sorted()
      do {
        try await rows.record(ModelLoginServed(owner: login.owner, login: login.login, served: served, at: now()))
        var saved = metadata
        saved["models"] = "\(served.count)"
        logger.info("login models listed", metadata: saved)
      } catch {
        var failed = metadata
        failed["error"] = "\(error)"
        logger.error("saving a login's models failed", metadata: failed)
      }
    }
  }
}
