import Foundation
import HarmonyCore
import KwiftDB

/// The account's Cloud computer as replies use it: found, and started when
/// its tunnel is offline (docs/DATA.md, Where a conversation works).
enum CloudComputerAccess {
  /// How long a reply waits for a Cloud that was not running to come online.
  static let startWait: Duration = .seconds(90)
  static let pollInterval: Duration = .seconds(1)

  /// `owner`'s Cloud device, if its tunnel ever registered.
  static func device(of owner: String, rows: HarmonyRows) async throws -> TunnelDeviceRecord? {
    try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)]).first(where: \.isCloud)
  }

  /// `owner`'s Cloud device, if its tunnel ever registered.
  static func device(of owner: String, database: Database) async throws -> TunnelDeviceRecord? {
    try await WorkerReads.read(database) { rows in try await device(of: owner, rows: rows) }
  }

  /// `owner`'s Cloud device once it is online: when it is not, asks for the
  /// Cloud to run (made on first use, resumed when paused) and waits up to
  /// `wait` for its tunnel. Answers the device as last read (offline, or nil
  /// before the first Cloud registered) when the wait runs out; with no
  /// `wait` (a server that makes no Cloud computers) it neither asks nor waits.
  static func online(
    owner: String, database: Database, server: SyncServer, now: @escaping @Sendable () -> Int64,
    wait: Duration?, clock: ContinuousClock = ContinuousClock()
  ) async throws -> TunnelDeviceRecord? {
    var device = try await device(of: owner, database: database)
    guard let wait, device?.isOnline(at: now()) != true else { return device }
    let asked = now()
    try await server.call(.cloudWant, CloudComputerWant(owner: owner, at: asked))
    let end = clock.now.advanced(by: wait)
    while clock.now < end {
      try await Task.sleep(for: pollInterval)
      let (current, record) = try await WorkerReads.read(database) { rows in
        (try await Self.device(of: owner, rows: rows), try await rows.find(CloudComputerRecord.Key(owner: owner)))
      }
      device = current
      if device?.isOnline(at: now()) == true { return device }
      // The worker could not start it (its reason is on the row): waiting
      // longer changes nothing.
      if let record, record.state == .failed, record.updated >= asked { return device }
    }
    return device
  }
}

/// Work's tunnel tools for a conversation on Cloud: the same tools as on a
/// Mac, run by the Cloud sandbox's tunnel (docs/DATA.md, Tunnel).
enum CloudTunnelTools {
  /// The tools for `conversation` when it is Work on Cloud in one of Cloud's
  /// Work folders; nil otherwise, and nil while the account has no Cloud
  /// tunnel after waiting for it.
  static func make(
    for conversation: ConversationRecord?, database: Database, server: SyncServer,
    now: @escaping @Sendable () -> Int64, wait: Duration?
  ) async throws -> TunnelTools? {
    guard let conversation, conversation.kind == .work, conversation.device == nil, let path = conversation.folder
    else { return nil }
    let owner = conversation.owner
    let folders = try await WorkerReads.read(database) { rows in
      try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    }
    // Cloud's folders are the account's folders with no device.
    guard folders.contains(where: { $0.path == path && $0.device == nil }) else { return nil }
    guard
      let cloud = try await CloudComputerAccess.online(
        owner: owner, database: database, server: server, now: now, wait: wait)
    else { return nil }
    return TunnelTools(
      owner: owner, conversation: conversation.conversation, device: cloud.device, folder: path,
      database: database, server: server, now: now)
  }
}
