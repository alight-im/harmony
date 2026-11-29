import Foundation
import HarmonyHSR
import HarmonyPluginWire

// Aven's HSR plugin (PLUGIN_ARCHITECTURE.md, Aven): agents post to rooms and
// read them. Each room is the App data value `room/<name>` (its messages,
// oldest first); `rooms` is the room names, most recently active first. Both
// are Kten bytes, as Aven's UI reads and writes them.
HarmonyHSRPlugin.run { request in
  let input = try JSONDecoder().decode(HSRAvenRequest.self, from: request.payload)
  switch request.operation {
  case "send":
    let room = try AvenRooms.checked(input.room)
    guard let from = input.from?.trimmingCharacters(in: .whitespacesAndNewlines), !from.isEmpty else {
      throw AvenError.missing("from")
    }
    guard let text = input.text, !text.isEmpty else { throw AvenError.missing("text") }
    let message = HSRAvenMessage(
      id: UUID().uuidString, from: from, text: text, sent: Int64(Date.now.timeIntervalSince1970 * 1_000))
    var messages = try AvenRooms.messages(in: room)
    messages.append(message)
    try HSR.appData.saveBytes(try PluginCodec.encode(Array(messages.suffix(AvenRooms.kept))), forKey: AvenRooms.key(room))
    var rooms = try AvenRooms.names()
    rooms.removeAll { $0 == room }
    rooms.insert(room, at: 0)
    try HSR.appData.saveBytes(try PluginCodec.encode(rooms), forKey: AvenRooms.index)
    return try JSONEncoder().encode(message)

  case "read":
    let room = try AvenRooms.checked(input.room)
    let messages = try AvenRooms.messages(in: room).filter { message in input.after.map { message.sent > $0 } ?? true }
    return try JSONEncoder().encode(messages)

  case "rooms":
    return try JSONEncoder().encode(try AvenRooms.names())

  case "direct":
    // `@a+b` with the names sorted: the same room whichever agent names it.
    guard let one = input.from?.trimmingCharacters(in: .whitespacesAndNewlines), !one.isEmpty else {
      throw AvenError.missing("one")
    }
    guard let other = input.other?.trimmingCharacters(in: .whitespacesAndNewlines), !other.isEmpty else {
      throw AvenError.missing("other")
    }
    return try JSONEncoder().encode(try AvenRooms.checked("@" + [one, other].sorted().joined(separator: "+")))

  default:
    throw AvenError.unsupported(request.operation)
  }
}

/// Aven's rooms in its App data.
enum AvenRooms {
  /// The newest messages a room keeps.
  static let kept = 1_000
  /// The key of the room names.
  static let index = "rooms"

  static func key(_ room: String) -> String { "room/\(room)" }

  /// `room` when it is a usable name: not empty, at most 100 characters.
  static func checked(_ room: String?) throws -> String {
    guard let room = room?.trimmingCharacters(in: .whitespacesAndNewlines), !room.isEmpty else {
      throw AvenError.missing("room")
    }
    guard room.count <= 100 else { throw AvenError.roomNameTooLong(room) }
    return room
  }

  static func messages(in room: String) throws -> [HSRAvenMessage] {
    guard let bytes = try HSR.appData.readBytes(forKey: key(room)) else { return [] }
    return try PluginCodec.decode([HSRAvenMessage].self, from: bytes)
  }

  static func names() throws -> [String] {
    guard let bytes = try HSR.appData.readBytes(forKey: index) else { return [] }
    return try PluginCodec.decode([String].self, from: bytes)
  }
}

enum AvenError: Error, CustomStringConvertible {
  case missing(String)
  case roomNameTooLong(String)
  case unsupported(String)

  var description: String {
    switch self {
    case .missing(let field): "Aven needs \(field)."
    case .roomNameTooLong(let room): "The room name is longer than 100 characters: \(room.prefix(40))…"
    case .unsupported(let operation): "Aven does not support the operation \(operation)."
    }
  }
}
