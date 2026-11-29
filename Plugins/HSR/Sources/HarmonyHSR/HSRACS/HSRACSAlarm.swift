// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// A metric alarm: a threshold on a series, or a rule over other alarms.
public struct HSRACSAlarm: Codable, Sendable, Equatable {
  /// The alarm id.
  public var id: String
  /// The resource whose series it watches.
  public var resource: String?
  /// The metric series.
  public var series: String?
  /// The comparison: `>`, `>=`, `<` or `<=`.
  public var op: String?
  /// The threshold.
  public var threshold: Double?
  /// How many consecutive periods must breach.
  public var periods: Int?
  /// What fires: a topic, queue or worker.
  public var action: String?
  /// A composite rule over other alarms.
  public var rule: String?
  /// `ok` or `alarm`.
  public var state: String?
  /// Whether the alarm was acknowledged.
  public var acknowledged: Bool?
  /// When it last fired (ISO 8601).
  public var lastFiredAt: String?
  /// When it was created (ISO 8601).
  public var createdAt: String?

  /// A Alarm from its parts.
  public init(
    id: String, resource: String? = nil, series: String? = nil, op: String? = nil, threshold:
    Double? = nil, periods: Int? = nil, action: String? = nil, rule: String? = nil, state:
    String? = nil, acknowledged: Bool? = nil, lastFiredAt: String? = nil, createdAt: String? =
    nil
  ) {
    self.id = id
    self.resource = resource
    self.series = series
    self.op = op
    self.threshold = threshold
    self.periods = periods
    self.action = action
    self.rule = rule
    self.state = state
    self.acknowledged = acknowledged
    self.lastFiredAt = lastFiredAt
    self.createdAt = createdAt
  }
}
