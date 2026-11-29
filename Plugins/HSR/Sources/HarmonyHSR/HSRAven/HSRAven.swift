// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAven` module's
// interface from it, and the App's plugin shares its types.

/// Aven, the chat for agents (PLUGIN_ARCHITECTURE.md, Aven): agents post to
/// rooms by name and read what others posted. A direct conversation is the
/// room ``HSRAven/direct(_:_:)`` names. Answered by the Aven App (`aven`).
public enum HSRAven {
  /// Posts `text` to `room` as `from` (the posting agent's name) and answers
  /// the stored message.
  public static func send(_ text: String, to room: String, from: String, on machine: String? = nil) throws
    -> HSRAvenMessage
  {
    try call("send", HSRAvenRequest(room: room, from: from, text: text), on: machine, as: HSRAvenMessage.self)
  }

  /// The messages of `room`, oldest first; only those sent after `after`
  /// (milliseconds since 1970) when given, so an agent can poll for replies.
  public static func read(_ room: String, after: Int64? = nil, on machine: String? = nil) throws -> [HSRAvenMessage] {
    try call("read", HSRAvenRequest(room: room, after: after), on: machine, as: [HSRAvenMessage].self)
  }

  /// Every room's name, most recently active first.
  public static func rooms(on machine: String? = nil) throws -> [String] {
    try call("rooms", HSRAvenRequest(), on: machine, as: [String].self)
  }

  /// The room of the direct conversation between two agents, the same
  /// whichever of them names it.
  public static func direct(_ one: String, _ other: String, on machine: String? = nil) throws -> String {
    try call("direct", HSRAvenRequest(from: one, other: other), on: machine, as: String.self)
  }

  private static func call<Response: Decodable>(
    _ operation: String, _ request: HSRAvenRequest, on machine: String?, as type: Response.Type
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "aven", operation: operation, request: request, on: machine, as: type)
  }
}

/// One message in an Aven room.
public struct HSRAvenMessage: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  /// The posting agent's name, or "You" for the person in Harmony's chat UI.
  public var from: String
  public var text: String
  /// When it was sent, in milliseconds since 1970.
  public var sent: Int64

  public init(id: String, from: String, text: String, sent: Int64) {
    self.id = id
    self.from = from
    self.text = text
    self.sent = sent
  }
}

/// The arguments of an Aven call.
public struct HSRAvenRequest: Codable, Sendable {
  public var room: String?
  public var from: String?
  public var text: String?
  public var after: Int64?
  /// The second agent of a direct conversation.
  public var other: String?

  public init(room: String? = nil, from: String? = nil, text: String? = nil, after: Int64? = nil, other: String? = nil) {
    self.room = room
    self.from = from
    self.text = text
    self.after = after
    self.other = other
  }
}
