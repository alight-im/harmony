import Foundation
import HarmonyCore
import Logging

/// Sends a debug build's log to the server: every line any `Logger` in the
/// process logs, which the server writes to its own log labelled
/// `device.<device>` (docs/DATA.md, Device logs).
///
/// Bootstrap it once, before the first `Logger` is made, then forward it
/// through the signed-in connection:
///
/// ```swift
/// let logs = DeviceLogs.bootstrap(device: "ios")
/// .task { await logs.forward(through: connection) }
/// ```
public struct DeviceLogs: Sendable {
  /// How often queued lines are sent.
  public static let interval: Duration = .seconds(1)

  /// The device's name in the server's log.
  public let device: String
  private let lines: AsyncStream<DeviceLogEntry>
  private let buffer: DeviceLogBuffer

  private init(device: String, lines: AsyncStream<DeviceLogEntry>, buffer: DeviceLogBuffer) {
    self.device = device
    self.lines = lines
    self.buffer = buffer
  }

  /// Makes every `Logger` print and queue its lines from `level` up.
  public static func bootstrap(device: String, level: Logger.Level = .debug) -> DeviceLogs {
    let (lines, queue) = AsyncStream.makeStream(of: DeviceLogEntry.self, bufferingPolicy: .bufferingNewest(DeviceLogBuffer.capacity))
    LoggingSystem.bootstrap { label in DeviceLogHandler(label: label, level: level, queue: queue) }
    let launch = Int64(Date().timeIntervalSince1970 * 1000)
    return DeviceLogs(device: device, lines: lines, buffer: DeviceLogBuffer(launch: launch))
  }

  /// Sends queued lines through `connection` every ``interval`` until the
  /// calling task is cancelled. Lines the server refuses or cannot be
  /// reached for wait for the next try. Forward from one task at a time.
  public func forward(through connection: HarmonyConnection) async {
    await withDiscardingTaskGroup { group in
      group.addTask {
        for await line in lines { await buffer.append(line) }
      }
      group.addTask {
        let logger = Logger(label: "harmony.device-logs")
        // Logged once per outage: this line is itself queued for the server.
        var failing = false
        while true {
          do { try await Task.sleep(for: Self.interval) } catch is CancellationError { return } catch {
            logger.error("device log forwarding stopped", metadata: ["error": "\(error)"])
            return
          }
          // Offline, a batch would sit in the replica as one more pending
          // mutation and take its turn from the work trying to reconnect.
          guard await connection.currentState == .connected else { continue }
          let batch = await buffer.take(DeviceLogBatch.maximumEntries)
          guard !batch.isEmpty else { continue }
          do {
            try await connection.sendDeviceLogs(DeviceLogBatch(device: device, entries: batch))
            failing = false
          } catch {
            await buffer.restore(batch)
            if !failing { logger.debug("device logs not sent; they are kept", metadata: ["error": "\(error)"]) }
            failing = true
          }
        }
      }
    }
  }
}
