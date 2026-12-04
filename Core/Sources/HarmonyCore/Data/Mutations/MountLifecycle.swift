import Foundation
import Kten
import KwiftDB

/// What happens to a conversation's mount as it is made and as the
/// conversation is deleted (docs/DATA.md, Mounts).
enum MountLifecycle {
  /// Records the answer of a `mount_workspace` call on its conversation: it
  /// works in the new mount, or in its folder when there was nothing to
  /// mount. A failed call changes nothing: the reply waiting for it fails.
  static func made(_ call: TunnelCallRecord, failed: Bool?, at: Int64, rows: HarmonyRows) async throws {
    guard failed == false else { return }
    let answer = try answer(of: call)
    if let folder = answer.made {
      guard isAbsolute(folder.path), isAbsolute(folder.root) else {
        throw FunctionFailure.refused("the mount's folder is not an absolute path")
      }
    }
    let key = ConversationRecord.Key(owner: call.owner, conversation: call.conversation)
    guard var conversation = try await rows.find(key) else {
      // Deleted while its mount was being made.
      if let folder = answer.made {
        try await remove(folder, device: call.device, of: call.conversation, owner: call.owner, at: at, rows: rows)
      }
      return
    }
    // Only the conversation's own computer, for the folder it was asked to
    // mount, and only once: Cloud's conversations name no computer.
    guard var mount = conversation.mount, mount.made == nil, call.folder == (mount.from ?? mount.source),
      conversation.device == nil || conversation.device == call.device
    else { return }
    if let folder = answer.made {
      mount.made = ConversationMount.Made(folder: folder, device: conversation.device)
      conversation.mount = mount
      conversation.folder = folder.path
    } else {
      conversation.mount = nil
    }
    try await rows.save(conversation)
  }

  /// Whether `path` is absolute on the computer that answered it: from the
  /// root, or on Windows from a drive or a share.
  static func isAbsolute(_ path: String) -> Bool {
    if path.hasPrefix("/") || path.hasPrefix("\\\\") { return true }
    let start = Array(path.prefix(3))
    return start.count == 3 && start[0].isASCII && start[0].isLetter && start[1] == ":" && "/\\".contains(start[2])
  }

  /// The mount a finished call answered with.
  static func answer(of call: TunnelCallRecord) throws -> MountAnswer {
    guard let output = call.output, let bytes = Data(base64Encoded: output) else {
      throw FunctionFailure.refused("the computer's answer about the mount is unreadable")
    }
    return try KtenDecoder().decode(MountAnswer.self, from: bytes)
  }

  /// Asks each computer to remove the mounts of `conversation`, just deleted,
  /// and of every sub-agent under it. A computer keeps a mount that holds
  /// anything, and one a conversation that stays still works in is left alone.
  static func deleted(_ conversation: ConversationRecord, at: Int64, rows: HarmonyRows) async throws {
    let owner = conversation.owner
    let gone = [conversation] + (try await subagents(under: conversation.conversation, owner: owner, rows: rows))
    var staying: [ConversationRecord] = []
    // Mounts are shared only between a chat and its own sub-agents.
    var root = conversation.parent
    var seenParents: Set<String> = [conversation.conversation]
    var top: String?
    while let id = root, seenParents.insert(id).inserted {
      top = id
      let record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: id))
      if let record { staying.append(record) }
      root = record?.parent
    }
    if let top {
      let deleted = Set(gone.map(\.conversation))
      staying += try await subagents(under: top, owner: owner, rows: rows).filter { !deleted.contains($0.conversation) }
    }
    var seen = Set(staying.compactMap { $0.mount?.made?.folder.root })
    for record in gone {
      guard let made = record.mount?.made, seen.insert(made.folder.root).inserted else { continue }
      guard let device = try await computer(made.device, owner: owner, rows: rows) else { continue }
      try await remove(made.folder, device: device, of: record.conversation, owner: owner, at: at, rows: rows)
    }
  }

  /// The sub-agents of `conversation`, theirs included.
  static func subagents(
    under conversation: String, owner: String, rows: HarmonyRows
  ) async throws -> [ConversationRecord] {
    var found: [ConversationRecord] = []
    var seen: Set<String> = [conversation]
    var parents = [conversation]
    while let parent = parents.popLast() {
      for child in try await rows.all(
        ConversationRecord.self, where: [.equals("owner", owner), .equals("parent", parent)])
      where seen.insert(child.conversation).inserted {
        found.append(child)
        parents.append(child.conversation)
      }
    }
    return found
  }

  /// The tunnel device a conversation's `device` names: itself, or Cloud's.
  private static func computer(_ device: String?, owner: String, rows: HarmonyRows) async throws -> String? {
    if let device { return device }
    return try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
      .first { $0.isCloud }?.device
  }

  /// Queues a `remove_mount` call, which waits until the computer is there.
  private static func remove(
    _ folder: MountedFolder, device: String, of conversation: String, owner: String, at: Int64, rows: HarmonyRows
  ) async throws {
    let input = TunnelCallInput(tool: .removeMount, timeout: 120, request: try KtenEncoder().encode(folder))
    try await rows.save(TunnelCallRecord(
      owner: owner, call: "remove-mount-\(conversation)", device: device, conversation: conversation,
      input: input, folder: folder.root, created: at, updated: at))
  }
}
