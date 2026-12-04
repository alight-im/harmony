import Foundation
import HarmonyCore
import Kten
import KwiftDB
import Testing

/// Conversations' own mounts of Work folders (docs/DATA.md, Mounts).
@Suite("Mounts")
struct MountTests {
  static let at: Int64 = 1_763_000_000_000
  static let folders = [WorkFolderRecord(owner: "ada", folder: "f", path: "/work/app", device: "mac")]

  /// A server with one Work folder on a computer, and Ada's replica.
  private static func start() async throws -> (SyncHarness, Replica) {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      for folder in folders { try await HarmonyRows(run).save(folder) }
      // Its agent reported that it makes mounts.
      try await HarmonyRows(run).save(Self.computer(mounts: true))
    }
    return (harness, try await harness.replica("ada"))
  }

  private static func computer(mounts: Bool?) -> TunnelDeviceRecord {
    TunnelDeviceRecord(
      owner: "ada", device: "mac", name: "Mac", platform: .macOS, keyHash: "key", created: at, mounts: mounts)
  }

  private static func mutate<Arguments: Encodable>(
    _ name: HarmonyMutationName, _ arguments: Arguments, on harness: SyncHarness, _ replica: Replica
  ) async throws {
    _ = try await replica.mutate(name: name.rawValue, arguments: try ValueEncoder().encode(arguments))
    try await harness.sync(replica)
  }

  private static func send(
    _ conversation: String, place: WorkPlaceChoice? = nil, parent: String? = nil, on harness: SyncHarness,
    _ replica: Replica
  ) async throws -> ConversationRecord {
    let new = NewConversation(
      title: "Chat", kind: .work, folder: parent == nil ? "/work/app" : nil,
      device: parent == nil ? "mac" : nil, parent: parent, place: place)
    try await mutate(.send, SendMessage(
      command: "k-\(conversation)", conversation: conversation, newConversation: new,
      message: "m-\(conversation)", parent: nil, text: "hello", at: at), on: harness, replica)
    return try await find(conversation, on: harness)
  }

  private static func find(_ conversation: String, on harness: SyncHarness) async throws -> ConversationRecord {
    try #require(try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: conversation))
    })
  }

  /// The computer answers a mount call for `conversation`.
  private static func answer(
    _ answer: MountAnswer, to conversation: String, folder: String = "/work/app", on harness: SyncHarness,
    _ replica: Replica
  ) async throws {
    let call = "mount-\(conversation)"
    try await harness.server.change { run in
      try await HarmonyRows(run).save(TunnelCallRecord(
        owner: "ada", call: call, device: "mac", conversation: conversation,
        input: TunnelCallInput(tool: .mountWorkspace), folder: folder, state: .running, created: at, updated: at))
    }
    try await mutate(.tunnelCallFinish, TunnelCallFinish(
      call: call, output: try KtenEncoder().encode(answer).base64EncodedString(), at: at + 1, failed: false),
      on: harness, replica)
  }

  private static let made = MountedFolder(path: "/home/m/app-chat", root: "/home/m/app-chat", system: .git)

  @Test("the account's choices are kept, and a save without them keeps them", .timeLimit(.minutes(1)))
  func preferences() async throws {
    let (harness, replica) = try await Self.start()
    try await Self.mutate(
      .preferencesSave, PreferencesSave(at: Self.at, workPlace: .folder, subagentMounts: false, pinnedFolded: true),
      on: harness, replica)
    try await Self.mutate(.preferencesSave, PreferencesSave(at: Self.at + 1), on: harness, replica)
    let stored = try await harness.server.change { run in
      try await HarmonyRows(run).find(PreferencesRecord.Key(owner: "ada"))
    }
    #expect(stored?.workPlace == .folder)
    #expect(stored?.subagentMounts == false)
    #expect(stored?.pinnedFolded == true)
    let chat = try await Self.send("c1", on: harness, replica)
    #expect(chat.mount == nil)
    let asked = try await Self.send("c2", place: .mount, on: harness, replica)
    #expect(asked.awaitsMount)
    await harness.close()
  }

  @Test("a new chat waits for its mount, then works in it and is listed by its folder", .timeLimit(.minutes(1)))
  func mountMade() async throws {
    let (harness, replica) = try await Self.start()
    let waiting = try await Self.send("c1", on: harness, replica)
    #expect(waiting.awaitsMount)
    #expect(!waiting.mayWork(in: "/work/app", on: "mac", folders: Self.folders))
    try await Self.answer(MountAnswer(made: Self.made), to: "c1", on: harness, replica)
    let mounted = try await Self.find("c1", on: harness)
    #expect(mounted.folder == Self.made.path)
    #expect(mounted.shownFolder == "/work/app")
    #expect(mounted.mayWork(in: Self.made.path, on: "mac", folders: Self.folders))
    // Another path, or the same one on another computer, is not opened.
    #expect(!mounted.mayWork(in: "/home/m", on: "mac", folders: Self.folders))
    #expect(!mounted.mayWork(in: Self.made.path, on: "other", folders: Self.folders))
    await harness.close()
  }

  @Test("repair keeps the draft and waits for a new mount on the original computer", .timeLimit(.minutes(1)))
  func repairFailedMount() async throws {
    let (harness, replica) = try await Self.start()
    let waiting = try await Self.send("c1", on: harness, replica)
    #expect(!waiting.canRepairMount)
    let draft = UnsentMessage(text: "hello")
    let replacement = WorkFolderRecord(owner: "ada", folder: "replacement", path: "/work/new", device: "mac")
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var failed = waiting
      failed.runState = .idle
      failed.failure = "mount failed"
      failed.unsent = draft
      try await rows.save(failed)
      try await rows.save(replacement)
      try await rows.save(WorkFolderRecord(owner: "ada", folder: "cloud", path: replacement.path))
      try await rows.save(WorkFolderRecord(owner: "bob", folder: "foreign", path: replacement.path, device: "mac"))
    }
    func repair(_ folder: String, path: String = "/work/new", revision: Int64? = nil) async throws
      -> SyncMutationOutcome?
    {
      let choice = WorkFolderRepair(
        conversation: "c1", device: "mac", source: "/work/app", revision: revision ?? waiting.updated,
        folder: folder, path: path, at: waiting.updated + 1)
      let number = try await replica.mutate(
        name: HarmonyMutationName.workFolderRepair.rawValue, arguments: try ValueEncoder().encode(choice))
      return SyncHarness.outcome(number, in: try await harness.sync(replica))
    }
    for id in ["cloud", "foreign", "missing"] {
      #expect(try await repair(id) == .failure("mount_folder_unavailable"))
    }
    #expect(try await repair("replacement", path: "/work/New") == .failure("mount_folder_unavailable"))
    #expect(try await repair("replacement", path: "/unexpected") == .failure("mount_folder_unavailable"))
    #expect(try await repair("replacement", revision: waiting.updated - 1) == .failure("mount_changed"))
    #expect(try await repair("replacement") == .value(.bool(true)))
    #expect(try await repair("replacement") == .failure("mount_changed"))
    let repaired = try await Self.find("c1", on: harness)
    #expect(repaired.device == waiting.device)
    #expect(repaired.folder == replacement.path && repaired.shownFolder == replacement.path)
    #expect(repaired.unsent == draft && repaired.failure != nil && repaired.runState == .idle)
    #expect(!repaired.mayWork(in: replacement.path, on: "mac", folders: [replacement]))
    try await Self.answer(MountAnswer(made: Self.made), to: "c1", on: harness, replica)
    #expect(try await Self.find("c1", on: harness).awaitsMount)
    var retry = SendMessage(
      command: "retry", conversation: "c1", message: "retried", parent: nil,
      text: draft.text, at: waiting.updated + 2)
    retry.restoringUnsent = true
    try await Self.mutate(.send, retry, on: harness, replica)
    let queued = try await Self.find("c1", on: harness)
    #expect(queued.awaitsMount && queued.runState == .queued && queued.unsent == nil)
    try await Self.answer(MountAnswer(made: Self.made), to: "c1", folder: replacement.path, on: harness, replica)
    let mounted = try await Self.find("c1", on: harness)
    #expect(!mounted.canRepairMount)
    #expect(mounted.mayWork(in: Self.made.path, on: "mac", folders: [replacement]))
    await harness.close()
  }

  @Test("a folder with nothing to mount is used itself", .timeLimit(.minutes(1)))
  func plainFolder() async throws {
    let (harness, replica) = try await Self.start()
    _ = try await Self.send("c1", on: harness, replica)
    try await Self.answer(MountAnswer(made: nil), to: "c1", on: harness, replica)
    let plain = try await Self.find("c1", on: harness)
    #expect(plain.mount == nil)
    #expect(plain.folder == "/work/app")
    #expect(plain.mayWork(in: "/work/app", on: "mac", folders: Self.folders))
    await harness.close()
  }

  @Test("a sub-agent gets a mount of the main agent's, or shares it", .timeLimit(.minutes(1)))
  func subagents() async throws {
    let (harness, replica) = try await Self.start()
    _ = try await Self.send("main", on: harness, replica)
    try await Self.answer(MountAnswer(made: Self.made), to: "main", on: harness, replica)
    let own = try await Self.send("own", parent: "main", on: harness, replica)
    #expect(own.awaitsMount)
    #expect(own.mount?.from == Self.made.path)
    #expect(own.shownFolder == "/work/app")
    let shared = try await Self.send("shared", place: .folder, parent: "main", on: harness, replica)
    #expect(!shared.awaitsMount)
    #expect(shared.ownMountPath == nil)
    #expect(shared.mayWork(in: Self.made.path, on: "mac", folders: Self.folders))
    await harness.close()
  }

  @Test("deleting a chat asks its computer to remove the mount once", .timeLimit(.minutes(1)))
  func deleteRemoves() async throws {
    let (harness, replica) = try await Self.start()
    _ = try await Self.send("main", on: harness, replica)
    try await Self.answer(MountAnswer(made: Self.made), to: "main", on: harness, replica)
    _ = try await Self.send("shared", place: .folder, parent: "main", on: harness, replica)
    try await Self.mutate(
      .conversationDelete, ConversationTarget(conversation: "shared", at: Self.at + 2), on: harness, replica)
    #expect(try await Self.removals(on: harness).isEmpty)
    try await Self.mutate(
      .conversationDelete, ConversationTarget(conversation: "main", at: Self.at + 3), on: harness, replica)
    let calls = try await Self.removals(on: harness)
    #expect(calls.map(\.folder) == [Self.made.root])
    #expect(calls.map(\.device) == ["mac"])
    await harness.close()
  }

  @Test("a computer that did not report mounts works in the folder, sub-agents too", .timeLimit(.minutes(1)))
  func oldComputer() async throws {
    let (harness, replica) = try await Self.start()
    try await harness.server.change { run in try await HarmonyRows(run).save(Self.computer(mounts: nil)) }
    let chat = try await Self.send("main", place: .mount, on: harness, replica)
    #expect(chat.mount == nil)
    let agent = try await Self.send("agent", place: .mount, parent: "main", on: harness, replica)
    #expect(agent.mount == nil)
    #expect(agent.mayWork(in: "/work/app", on: "mac", folders: Self.folders))
    await harness.close()
  }

  @Test("picking another folder clears the mount's source and keeps it to clean up", .timeLimit(.minutes(1)))
  func pickedAnother() async throws {
    let (harness, replica) = try await Self.start()
    _ = try await Self.send("main", on: harness, replica)
    try await Self.answer(MountAnswer(made: Self.made), to: "main", on: harness, replica)
    try await Self.mutate(
      .conversationSave, ConversationSave(conversation: "main", folder: "/work/other", at: Self.at + 2),
      on: harness, replica)
    let moved = try await Self.find("main", on: harness)
    #expect(moved.shownFolder == "/work/other")
    #expect(!moved.awaitsMount)
    #expect(moved.mount?.made?.folder == Self.made)
    try await Self.mutate(
      .conversationDelete, ConversationTarget(conversation: "main", at: Self.at + 3), on: harness, replica)
    #expect(try await Self.removals(on: harness).map(\.folder) == [Self.made.root])
    await harness.close()
  }

  @Test("deleting a chat reaches its grandchildren's mounts, and never one a staying chat uses", .timeLimit(.minutes(1)))
  func deleteTree() async throws {
    let (harness, replica) = try await Self.start()
    let windows = MountedFolder(path: #"C:\m\leaf"#, root: #"C:\m\leaf"#, system: .git)
    _ = try await Self.send("main", on: harness, replica)
    try await Self.answer(MountAnswer(made: Self.made), to: "main", on: harness, replica)
    _ = try await Self.send("child", place: .folder, parent: "main", on: harness, replica)
    // A sub-agent's own sub-agent, with a mount of its own.
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      var leaf = try #require(try await rows.find(ConversationRecord.Key(owner: "ada", conversation: "child")))
      leaf.conversation = "leaf"
      leaf.parent = "child"
      leaf.mount = ConversationMount(source: "/work/app", from: Self.made.path)
      try await rows.save(leaf)
    }
    try await Self.answer(
      MountAnswer(made: windows), to: "leaf", folder: Self.made.path, on: harness, replica)
    try await Self.mutate(
      .conversationDelete, ConversationTarget(conversation: "child", at: Self.at + 2), on: harness, replica)
    #expect(try await Self.removals(on: harness).map(\.folder) == [windows.root])
    await harness.close()
  }

  private static func removals(on harness: SyncHarness) async throws -> [TunnelCallRecord] {
    try await harness.server.change { run in
      try await HarmonyRows(run).all(TunnelCallRecord.self, where: [.equals("owner", "ada")])
        .filter { $0.input.tool == TunnelTool.removeMount.rawValue }
    }
  }
}
