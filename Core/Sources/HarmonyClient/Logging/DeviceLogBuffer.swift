import HarmonyCore

/// The lines ``DeviceLogs`` has not sent yet, numbered in the order they
/// were logged. Holds at most ``capacity`` lines and drops the oldest beyond.
actor DeviceLogBuffer {
  static let capacity = 5_000

  private var lines: [DeviceLogEntry] = []
  private var next = 0
  private let launch: Int64

  /// - Parameter launch: When this run of the app started, in milliseconds;
  ///   it leads every line's id so ids keep increasing across launches.
  init(launch: Int64) { self.launch = launch }

  func append(_ line: DeviceLogEntry) {
    var line = line
    line.entry = Self.id(launch: launch, number: next)
    next += 1
    lines.append(line)
    if lines.count > Self.capacity { lines.removeFirst(lines.count - Self.capacity) }
  }

  /// Takes up to `limit` of the oldest lines.
  func take(_ limit: Int) -> [DeviceLogEntry] {
    let taken = Array(lines.prefix(limit))
    lines.removeFirst(taken.count)
    return taken
  }

  /// Puts lines that could not be sent back in front of the rest.
  func restore(_ unsent: [DeviceLogEntry]) {
    lines = Array((unsent + lines).suffix(Self.capacity))
  }

  /// A fixed-width id that sorts in logging order.
  static func id(launch: Int64, number: Int) -> String {
    let time = String(launch)
    let count = String(number)
    return String(repeating: "0", count: max(0, 13 - time.count)) + time + "-"
      + String(repeating: "0", count: max(0, 9 - count.count)) + count
  }
}
