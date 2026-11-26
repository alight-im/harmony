import HarmonyCore
import KwiftDB
import Logging

/// Writes the log lines debug builds send (`device_logs`) to the server's
/// log, labelled `device.<device>`, then deletes them (docs/DATA.md, Device
/// logs).
public struct DeviceLogPrinter: Sendable {
  /// How often the table is read.
  public static let interval: Duration = .seconds(1)

  private static let logger = Logger(label: "harmony.device-logs")

  private let server: SyncServer
  private let database: Database

  public init(server: SyncServer, database: Database) {
    self.server = server
    self.database = database
  }

  /// Prints and deletes new lines every ``interval`` until cancelled.
  public func run() async {
    while !Task.isCancelled {
      do { try await printWaiting() } catch {
        Self.logger.error("device logs not printed", metadata: ["error": "\(error)"])
      }
      do { try await Task.sleep(for: Self.interval) } catch { return }
    }
  }

  /// Prints every waiting line in the order each device logged them, then
  /// deletes them.
  func printWaiting() async throws {
    let lines = try await WorkerReads.read(database) { rows in try await rows.all(DeviceLogRecord.self) }
    guard !lines.isEmpty else { return }
    for line in lines.sorted(by: { ($0.device, $0.entry) < ($1.device, $1.entry) }) {
      var logger = Logger(label: "device.\(line.device)")
      // Lines come at the level the device logged them; none is dropped here.
      logger.logLevel = .trace
      var metadata: Logger.Metadata = ["owner": "\(line.owner)", "label": "\(line.label)"]
      if let extra = line.metadata { metadata["metadata"] = "\(extra)" }
      logger.log(level: Logger.Level(rawValue: line.level) ?? .info, "\(line.message)", metadata: metadata)
    }
    try await server.call(.deviceLogsPrinted, DeviceLogsPrinted(lines: lines.map(\.key)))
  }
}
