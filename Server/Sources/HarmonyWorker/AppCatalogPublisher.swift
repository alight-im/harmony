import Foundation
import HarmonyCore
import KwiftDB
import Kten
import Logging

/// Publishes the Apps the operator put in `<data>/apps/` (`harmony app
/// publish`) at start and whenever they change, checking every minute
/// (PLUGIN_ARCHITECTURE.md, The Plugins page). It reads only the small
/// `<app>.app` descriptions, never the `.hsr` files, so a large App costs
/// harmonyd no memory. The packages a publication leaves unreferenced are
/// deleted once it has committed (``AppPackageReleaser``).
public struct AppCatalogPublisher: Sendable {
  static let interval = Duration.seconds(60)

  let directory: URL
  let owner: String?
  let server: SyncServer
  let packages: AppPackageReleaser
  private let logger = Logger(label: "harmony.app-catalog")

  public init(dataDirectory: URL, owner: String?, server: SyncServer, packages: AppPackageReleaser) {
    directory = dataDirectory.appending(path: "apps", directoryHint: .isDirectory)
    self.owner = owner
    self.server = server
    self.packages = packages
  }

  /// Publishes now and after every change, until cancelled.
  public func run() async {
    var last: [AppPublication]?
    while !Task.isCancelled {
      do {
        let apps = try read()
        if apps != last {
          let at = Int64(Date().timeIntervalSince1970 * 1000)
          let answer = try await server.call(
            .appCatalogPublish, AppCatalogPublication(apps: apps, owner: owner, at: at), answer: AppCatalogAnswer.self)
          logger.info("apps published", metadata: [
            "apps": "\(apps.map(\.app))", "changed": "\(answer.changed)", "unreferenced": "\(answer.unreferenced.count)",
          ])
          await packages.release(answer.unreferenced)
          for app in apps where answer.refused.contains(app.app) {
            logger.error("app publication refused: its account is not a member of its publisher", metadata: [
              "app": "\(app.app)", "publisher": "\(app.publisher ?? app.details.publisher)",
              "publishedBy": "\(app.publishedBy ?? owner ?? "(nobody)")",
            ])
          }
          last = apps
        }
      } catch is CancellationError {
        return
      } catch {
        logger.error("apps not published", metadata: ["directory": "\(directory.path)", "error": "\(error)"])
      }
      do { try await Task.sleep(for: Self.interval) } catch { return }
    }
  }

  /// Every `<app>.app` in the directory, by App id; none when it does not
  /// exist yet.
  func read() throws -> [AppPublication] {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "app" }
    return try files.map { try KtenDecoder().decode(AppPublication.self, from: Data(contentsOf: $0)) }
      .sorted { $0.app < $1.app }
  }
}
