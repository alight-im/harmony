import Foundation
import Kten
import KwiftDB

/// A direct request from the Work file picker. An input may name up to
/// sixteen files for a PDF, each with a path up to 1024 bytes.
public struct FileWorkCall: Codable, Sendable {
  private static let marker = Data("HarmonyFileWork\0".utf8)
  private static let actions: Set<String> = ["formats", "convert", "inspect", "image", "pdf", "encode", "decode"]

  /// A fixed picker action.
  public let operation: String
  /// Typed picker arguments only.
  public let payload: Data

  /// Identify the dedicated file picker envelope.
  public static func matches(_ data: Data) -> Bool { data.starts(with: marker) }

  /// Send only the picker selection, without any actor or folder claim.
  public static func encode(operation: String, payload: Data) throws -> Data {
    let value = Self(operation: operation, payload: payload)
    try value.validate()
    return marker + (try KtenEncoder().encode(value))
  }

  /// Verify the marker and limits at both the account and tunnel boundaries.
  public static func decode(_ data: Data) throws -> FileWorkCall {
    guard matches(data), data.count <= 20 * 1024 else { throw FunctionFailure.refused("Invalid file conversion request.") }
    let value = try KtenDecoder().decode(Self.self, from: Data(data.dropFirst(marker.count)))
    try value.validate()
    return value
  }

  private func validate() throws {
    guard Self.actions.contains(operation), !payload.isEmpty, payload.count <= (operation == "pdf" ? 18 * 1024 : 4096) else {
      throw FunctionFailure.refused("Choose a file action and files in the current Work folder.")
    }
  }

  /// Check the current conversation and exact folder on its paired computer.
  public static func permits(
    _ chat: ConversationRecord?, owner: String, conversation: String, device: String, folder: String
  ) -> Bool {
    WorkToolboxAccess.permits(chat, owner: owner, conversation: conversation, device: device, folder: folder)
  }
}
