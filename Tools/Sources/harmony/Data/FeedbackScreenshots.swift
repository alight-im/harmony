import Foundation
import HarmonyClient
import HarmonyCore

/// Downloads feedback reports' screenshots from the server's file store,
/// over HTTP with the same sign-in as sync, as the apps move bytes
/// (docs/DATA.md, Moving bytes).
struct FeedbackScreenshots: Sendable {
  var server: AccountServer

  /// Writes the first image as `<report>.jpg`, followed by `<report>-2.jpg`, etc.
  func download(_ listed: [FeedbackReportListing], into folder: URL) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let cache = FileManager.default.temporaryDirectory
      .appending(path: "harmony-cli-files-\(UUID().uuidString.lowercased())", directoryHint: .isDirectory)
    defer {
      do {
        if FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)) {
          try FileManager.default.removeItem(at: cache)
        }
      } catch {
        FileHandle.standardError.write(Data("could not remove \(cache.path): \(error)\n".utf8))
      }
    }
    let credentials = server.credentials
    let transfer = FileTransfer(
      base: FileTransfer.base(forSyncHost: server.host), credentials: { credentials }, directory: cache)
    for item in listed {
      for (index, key) in item.report.allScreenshots.enumerated() {
        // The report holds the store key, `files/<owner>/<file>`; the route takes the file.
        let file = String(key.split(separator: "/").last ?? Substring(key))
        let data: Data
        do { data = try await transfer.data(for: file) } catch {
          throw FeedbackScreenshotFailure(report: item.report.report, key: key, reason: "\(error)")
        }
        let suffix = index == 0 ? "" : "-\(index + 1)"
        try data.write(to: folder.appending(path: "\(item.report.report)\(suffix).jpg"), options: .atomic)
      }
    }
  }
}

/// A screenshot that could not be downloaded.
struct FeedbackScreenshotFailure: Error, CustomStringConvertible {
  var report: String
  var key: String
  var reason: String

  var description: String { "could not download the screenshot \(key) of report \(report): \(reason)" }
}
