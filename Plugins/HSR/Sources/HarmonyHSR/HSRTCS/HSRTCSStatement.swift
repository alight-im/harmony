// Part of the `HSRTCS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One statement of an IAM policy. Default deny; an explicit deny wins over every allow.
public struct HSRTCSStatement: Codable, Sendable, Equatable {
  /// The statement's id.
  public var sid: String?
  /// `allow` or `deny`.
  public var effect: String
  /// The actions, such as `compute:*`.
  public var actions: [String]
  /// The resource ARN patterns.
  public var resources: [String]

  /// A Statement from its parts.
  public init(sid: String? = nil, effect: String, actions: [String], resources: [String]) {
    self.sid = sid
    self.effect = effect
    self.actions = actions
    self.resources = resources
  }
}
