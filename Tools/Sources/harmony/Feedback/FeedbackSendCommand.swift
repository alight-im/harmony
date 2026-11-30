import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

extension FeedbackCommand {
  /// `harmony feedback send "text" [--image <jpeg>]…`: sends a report the
  /// way the apps do, each image uploaded first (docs/CLI.md, Data;
  /// docs/DATA.md, Feedback reports).
  struct Send: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "send", abstract: "Send a feedback report with optional images.")

    @Argument(help: "What happened, or what would make Harmony better.")
    var text = ""
    @Option(help: "bug or idea.")
    var kind = "bug"
    @Option(help: "JPEG image to attach; repeat for several.", completion: .file())
    var image: [String] = []
    @Option(help: "Screen this report concerns.")
    var screen = "CLI"
    @Option(help: "Conversation this report concerns.")
    var conversation: String?
    @Option(help: "Severity from 1 (minor) to 4 (critical).")
    var severity: Int?
    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      guard let kind = FeedbackKind(rawValue: kind) else { throw ValidationError("Kind must be bug or idea.") }
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !image.isEmpty else {
        throw ValidationError("Give text or at least one image.")
      }
      let severityValue: FeedbackSeverity?
      if let severity {
        guard let parsed = FeedbackSeverity(rawValue: severity) else { throw ValidationError("Severity must be 1 to 4.") }
        severityValue = parsed
      } else {
        severityValue = nil
      }
      let images = try image.map { path in
        let data = try Data(contentsOf: URL(filePath: path))
        guard data.starts(with: [0xff, 0xd8, 0xff]) else {
          throw ValidationError("Image \(path) is not a JPEG.")
        }
        return data
      }
      let server = try connection.resolve()
      let credentials = server.credentials
      let cache = FileManager.default.temporaryDirectory
        .appending(path: "harmony-cli-files-\(UUID().uuidString.lowercased())", directoryHint: .isDirectory)
      defer {
        // The folder exists only once an image was uploaded.
        if FileManager.default.fileExists(atPath: cache.path(percentEncoded: false)) {
          do { try FileManager.default.removeItem(at: cache) } catch {
            FileHandle.standardError.write(Data("could not remove \(cache.path): \(error)\n".utf8))
          }
        }
      }
      let transfer = FileTransfer(
        base: FileTransfer.base(forSyncHost: server.host), credentials: { credentials }, directory: cache)
      var locations: [String] = []
      for data in images {
        locations.append(try await transfer.upload(data, file: UUID().uuidString.lowercased()))
      }
      let report = UUID().uuidString.lowercased()
      let save = FeedbackReportSave(
        report: report, kind: kind, text: text, screenshot: locations.first, device: "CLI",
        system: ProcessInfo.processInfo.operatingSystemVersionString, app: "harmony CLI", screen: screen,
        conversation: conversation, severity: severityValue, at: Int64(Date().timeIntervalSince1970 * 1000),
        additionalScreenshots: locations.count > 1 ? Array(locations.dropFirst()) : nil)
      try await server.connect { try await $0.sendFeedback(save) }
      print("feedback \(report)")
    }
  }
}
