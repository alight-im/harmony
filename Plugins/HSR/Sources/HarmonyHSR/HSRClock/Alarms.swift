/// Alarms for the active personal Alight Account on this computer.
/// A saved alarm needs a device installation report before it is confirmed.
public enum HSRClock {
  /// Choose an on-device task or remove the current task during an edit.
  public enum Mission: String, Codable, Sendable {
    case arithmetic
    case qrCode
    case remove
  }

  /// One recurring local time. Sunday is 1 and Saturday is 7.
  public struct Weekly: Codable, Sendable {
    public var hour: Int
    public var minute: Int
    public var weekdays: [Int]

    public init(hour: Int, minute: Int, weekdays: [Int]) {
      self.hour = hour
      self.minute = minute
      self.weekdays = weekdays
    }
  }

  /// Supply either a one-time instant or weekly days on creation.
  /// Only specified fields change during an edit.
  public struct Alarm: HSRRequest {
    /// Text shown when the alarm rings. Use an empty label for the default.
    public var label: String?
    /// A one-time instant in Unix seconds.
    public var at: Int64?
    /// A weekly time in each device's current time zone.
    public var weekly: Weekly?
    /// Defaults to enabled on creation and unchanged on edit.
    public var enabled: Bool?
    /// Omit this on edit to preserve the saved mission.
    public var mission: Mission?
    /// Only for qrCode. Supply the lowercase SHA-256 digest, never the scanned text.
    public var qrDigest: String?
    public init() {}

    /// Reject malformed mission values before anything is sent to the host.
    public func encode(to encoder: any Encoder) throws {
      if mission == .qrCode {
        guard let qrDigest, qrDigest.utf8.count == 64,
              qrDigest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
          throw HSRPluginCallError.answeredWithError("Supply the QR code's 64-character lowercase SHA-256 digest.")
        }
      } else if qrDigest != nil {
        throw HSRPluginCallError.answeredWithError("Supply qrDigest only for a QR code mission.")
      }
      var fields = encoder.container(keyedBy: CodingKeys.self)
      try fields.encodeIfPresent(label, forKey: .label)
      try fields.encodeIfPresent(at, forKey: .at)
      try fields.encodeIfPresent(weekly, forKey: .weekly)
      try fields.encodeIfPresent(enabled, forKey: .enabled)
      try fields.encodeIfPresent(mission, forKey: .mission)
      try fields.encodeIfPresent(qrDigest, forKey: .qrDigest)
    }

    private enum CodingKeys: String, CodingKey {
      case label, at, weekly, enabled, mission, qrDigest
    }
  }

  /// Saved alarms and their most recent installation reports. Refresh before editing.
  public static func list() throws -> HSRCommandResult {
    try call("list", HSRClockRequest())
  }

  /// Save a new alarm. Check list again after the device syncs.
  public static func create(_ alarm: Alarm) throws -> HSRCommandResult {
    try call("create", HSRClockRequest(alarm: alarm))
  }

  /// Update the label, schedule, enabled state or wake mission of one or more alarms.
  public static func edit(_ ids: [String], _ alarm: Alarm) throws -> HSRCommandResult {
    try call("edit", HSRClockRequest(ids: ids, alarm: alarm))
  }

  /// Enable the current alarms identified by their stable UUIDs.
  public static func enable(_ ids: [String]) throws -> HSRCommandResult {
    try call("enable", HSRClockRequest(ids: ids))
  }

  /// Disable the selected alarms without deleting them.
  public static func disable(_ ids: [String]) throws -> HSRCommandResult {
    try call("disable", HSRClockRequest(ids: ids))
  }

  /// Delete the selected alarms. Devices cancel them upon their next sync.
  public static func delete(_ ids: [String]) throws -> HSRCommandResult {
    try call("delete", HSRClockRequest(ids: ids))
  }

  private static func call(_ operation: String, _ request: HSRClockRequest) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "clock", operation: operation, request: request, on: nil, as: HSRCommandResult.self)
  }
}

/// The Clock App's typed payload. A script cannot choose a credential or service origin.
public struct HSRClockRequest: Codable, Sendable {
  public var ids: [String]
  public var alarm: HSRClock.Alarm?
  public init(ids: [String] = [], alarm: HSRClock.Alarm? = nil) {
    self.ids = ids
    self.alarm = alarm
  }
}
