import Foundation
import Kten
import KwiftDB

/// A direct request from the Work video picker. A forwarded HSR message
/// cannot be mistaken for this request, or select its plugin or computer.
public struct VideoWorkCall: Codable, Sendable {
  private static let marker = Data("HarmonyVideoWork\0".utf8)
  private static let actions: Set<String> = [
    "inspect", "thumbnail", "contactSheet", "sample", "trim", "crop", "proxy", "transcode", "extractAudio",
  ]

  /// A fixed picker action.
  public let operation: String
  /// Its typed HSR arguments.
  public let payload: Data

  /// Identify the dedicated Work picker envelope.
  public static func matches(_ data: Data) -> Bool { data.starts(with: marker) }

  /// Send only the picker selection, without any actor or folder claim.
  public static func encode(operation: String, payload: Data) throws -> Data {
    let value = Self(operation: operation, payload: payload)
    try value.validate()
    return marker + (try KtenEncoder().encode(value))
  }

  /// Verify the marker and limits at both the account and tunnel boundaries.
  public static func decode(_ data: Data) throws -> VideoWorkCall {
    guard matches(data), data.count <= 8192 else { throw FunctionFailure.refused("Invalid video request.") }
    let value = try KtenDecoder().decode(Self.self, from: Data(data.dropFirst(marker.count)))
    try value.validate()
    return value
  }

  private func validate() throws {
    guard Self.actions.contains(operation), !payload.isEmpty, payload.count <= 4096 else {
      throw FunctionFailure.refused("Choose a video action and files in the current Work folder.")
    }
  }

  /// Check the current conversation and exact folder on its paired computer.
  public static func permits(
    _ chat: ConversationRecord?, owner: String, conversation: String, device: String, folder: String
  ) -> Bool {
    WorkToolboxAccess.permits(chat, owner: owner, conversation: conversation, device: device, folder: folder)
  }
}

/// Shared account and folder boundary for direct picker actions and script plugins.
public enum WorkToolboxAccess {
  /// Never let a delegate, private app, child session or stale folder inherit file access.
  public static func permits(
    _ chat: ConversationRecord?, owner: String, conversation: String, device: String, folder: String
  ) -> Bool {
    guard !owner.isEmpty, !conversation.isEmpty, !device.isEmpty, folder.hasPrefix("/"), folder != "/",
          let chat, chat.owner == owner, chat.conversation == conversation, chat.device == device,
          chat.kind == .work, chat.parent == nil, chat.review == nil, chat.isListed, chat.archived == nil,
          let path = chat.folder, path.utf8.elementsEqual(folder.utf8) else { return false }
    return true
  }
}
