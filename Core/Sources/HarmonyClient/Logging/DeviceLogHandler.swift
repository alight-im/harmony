import Foundation
import HarmonyCore
import Logging

/// A swift-log handler for debug builds: prints each line like
/// `StreamLogHandler` and queues it for ``DeviceLogs`` to send to the server.
struct DeviceLogHandler: LogHandler {
  var logLevel: Logger.Level
  var metadata: Logger.Metadata = [:]
  private var printer: StreamLogHandler
  private let label: String
  private let queue: AsyncStream<DeviceLogEntry>.Continuation

  init(label: String, level: Logger.Level, queue: AsyncStream<DeviceLogEntry>.Continuation) {
    self.label = label
    self.logLevel = level
    self.queue = queue
    printer = StreamLogHandler.standardOutput(label: label)
    printer.logLevel = level
  }

  subscript(metadataKey key: String) -> Logger.Metadata.Value? {
    get { metadata[key] }
    set { metadata[key] = newValue }
  }

  func log(event: LogEvent) {
    printer.log(event: event)
    let merged = metadata.merging(event.metadata ?? [:]) { $1 }
    let pairs = merged.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    queue.yield(DeviceLogEntry(
      entry: "", level: event.level.rawValue, label: label, message: event.message.description,
      metadata: pairs.isEmpty ? nil : pairs, at: Int64(Date().timeIntervalSince1970 * 1000)))
  }
}
