import Foundation
import HarmonyCore
import KwiftDB
import Synchronization
import Testing

@testable import HarmonyWorker

/// Cloud is the person's own computer, their ACS sandbox: a conversation
/// works there until they pick one of their machines, and every request uses
/// only the logins the conversation's computer holds (docs/DATA.md, Where a
/// conversation works; Model logins).
@Suite("Cloud computers")
struct CloudComputerTests {
  static let owner = "ada"
  static let cloud = "cloud-device"
  static let mac = "mac-device"

  static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

  /// Saves the account's computers: the Cloud and a Mac, both seen just now.
  static func computers(_ harness: SyncHarness, cloudSeen: Bool = true) async throws {
    let now = now()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(TunnelDeviceRecord(
        owner: owner, device: cloud, name: "Cloud", platform: .linux, keyHash: "hash",
        seen: cloudSeen ? now : nil, created: now, cloud: true))
      try await rows.save(TunnelDeviceRecord(
        owner: owner, device: mac, name: "Studio", platform: .macOS, keyHash: "hash", seen: now, created: now))
    }
  }

  /// A conversation made the way the apps make one: `device` nil unless the
  /// person picked a machine.
  static func conversation(
    _ harness: SyncHarness, id: String, device: String? = nil, kind: ConversationKind = .chat, folder: String? = nil
  ) async throws {
    let now = now()
    try await harness.server.change { run in
      try await HarmonyRows(run).save(ConversationRecord(
        owner: owner, conversation: id, title: "Chat", kind: kind, folder: folder, device: device,
        created: now, updated: now))
    }
  }

  static func login(_ id: String, holder: String?) -> ModelLoginRecord {
    ModelLoginRecord(
      owner: owner, login: id, provider: .claude, email: "\(id)@example.com", order: 0,
      access: "access-\(id)", refresh: "refresh-\(id)", expires: 2_000, created: 1_000, updated: 1_000,
      holder: holder)
  }

  // MARK: Routing

  @Test("a new conversation works on Cloud and uses only the logins Cloud holds")
  func cloudByDefault() async throws {
    let harness = try await SyncHarness()
    try await Self.computers(harness)
    try await Self.conversation(harness, id: "c1")
    let rows = ModelLoginRows(server: harness.server, database: harness.database)

    let computer = ModelLoginComputer.cloud(device: Self.cloud)
    let logins = [Self.login("on-cloud", holder: Self.cloud), Self.login("on-mac", holder: Self.mac),
                  Self.login("before-holders", holder: nil)]
    let route = try await rows.route(
      for: ModelLoginScope(owner: Self.owner, conversation: "c1"), provider: .claude, logins: logins,
      offersCloud: true, now: Self.now())
    #expect(route == .through(computer))
    #expect(ModelLoginHolding.eligible(logins, on: computer).map(\.login) == ["on-cloud"])
    // Cloud never takes a login it did not sign in to.
    #expect(ModelLoginHolding.taken(Self.login("before-holders", holder: nil), by: computer) == nil)
    await harness.close()
  }

  @Test("Cloud holding no login of a provider sends through the machine that holds one")
  func cloudWithoutLogins() async throws {
    let harness = try await SyncHarness()
    try await Self.computers(harness)
    try await Self.conversation(harness, id: "c1")
    let rows = ModelLoginRows(server: harness.server, database: harness.database)

    let elsewhere = [Self.login("on-mac", holder: Self.mac), Self.login("before-holders", holder: nil)]
    #expect(ModelLoginHolding.eligible(elsewhere, on: .cloud(device: Self.cloud)).isEmpty)
    let route = try await rows.route(
      for: ModelLoginScope(owner: Self.owner, conversation: "c1"), provider: .claude, logins: elsewhere,
      offersCloud: true, now: Self.now())
    #expect(route == .through(.device(Self.mac, name: "Studio")))
    // Before the account's Cloud ever registered, Cloud holds nothing.
    #expect(ModelLoginHolding.eligible([Self.login("x", holder: Self.cloud)], on: .cloud(device: nil)).isEmpty)
    await harness.close()
  }

  @Test("a conversation on a picked machine uses that machine's logins, never Cloud's")
  func pickedMachine() async throws {
    let harness = try await SyncHarness()
    try await Self.computers(harness)
    try await Self.conversation(harness, id: "c2", device: Self.mac)
    let rows = ModelLoginRows(server: harness.server, database: harness.database)

    let computer = ModelLoginComputer.device(Self.mac, name: "Studio")
    let logins = [Self.login("on-cloud", holder: Self.cloud), Self.login("on-mac", holder: Self.mac),
                  Self.login("before-holders", holder: nil)]
    let route = try await rows.route(
      for: ModelLoginScope(owner: Self.owner, conversation: "c2"), provider: .claude, logins: logins,
      offersCloud: true, now: Self.now())
    #expect(route == .through(computer))
    #expect(Set(ModelLoginHolding.eligible(logins, on: computer).map(\.login)) == ["on-mac", "before-holders"])
    // A login from before holders becomes the machine's once it served it.
    #expect(ModelLoginHolding.taken(Self.login("before-holders", holder: nil), by: computer)?.holder == Self.mac)
    #expect(ModelLoginHolding.taken(Self.login("on-mac", holder: Self.mac), by: computer) == nil)
    await harness.close()
  }

  @Test("an account's own job, with no conversation, may use any login")
  func accountJob() async throws {
    let harness = try await SyncHarness()
    let rows = ModelLoginRows(server: harness.server, database: harness.database)
    let logins = [Self.login("a", holder: Self.cloud), Self.login("b", holder: Self.mac)]
    let route = try await rows.route(
      for: ModelLoginScope(owner: Self.owner), provider: .claude, logins: logins, offersCloud: true, now: Self.now())
    #expect(route == .through(nil))
    #expect(ModelLoginHolding.eligible(logins, on: nil).count == 2)
    await harness.close()
  }

  // MARK: Tools

  @Test("Work on Cloud gets the computer tools, run by the Cloud's tunnel")
  func cloudTools() async throws {
    let harness = try await SyncHarness()
    try await Self.computers(harness)
    try await harness.server.change { run in
      try await HarmonyRows(run).save(WorkFolderRecord(owner: Self.owner, folder: "f1", path: "/data/work"))
    }
    try await Self.conversation(harness, id: "w1", kind: .work, folder: "/data/work")
    let conversation = try await harness.find(ConversationRecord.Key(owner: Self.owner, conversation: "w1"))

    let tools = try await CloudTunnelTools.make(
      for: conversation, database: harness.database, server: harness.server, now: Self.now, wait: nil)
    #expect(tools?.device == Self.cloud)
    #expect(tools?.folder == "/data/work")
    #expect(tools?.tools.isEmpty == false)
    // A machine's own conversation is not Cloud's.
    try await Self.conversation(harness, id: "w2", device: Self.mac, kind: .work, folder: "/data/work")
    let onMac = try await harness.find(ConversationRecord.Key(owner: Self.owner, conversation: "w2"))
    let onMacTools = try await CloudTunnelTools.make(
      for: onMac, database: harness.database, server: harness.server, now: Self.now, wait: nil)
    #expect(onMacTools?.device == nil)
    await harness.close()
  }

  @Test("a reply on Cloud asks for the Cloud to run when its tunnel is offline")
  func firstUseAsks() async throws {
    let harness = try await SyncHarness()
    try await Self.conversation(harness, id: "w1", kind: .work)
    let device = try await CloudComputerAccess.online(
      owner: Self.owner, database: harness.database, server: harness.server, now: Self.now, wait: .zero)
    #expect(device == nil)
    let record = try await harness.find(CloudComputerRecord.Key(owner: Self.owner))
    #expect(record?.desired == .running)
    #expect(record?.work == CloudComputerRecord.pendingWork)
    await harness.close()
  }

  // MARK: The Cloud's device

  @Test("saving a Cloud makes it the only one and gives Cloud a Work folder")
  func cloudDeviceSave() async throws {
    let harness = try await SyncHarness()
    let replica = try await harness.replica(Self.owner)
    for device in ["first-cloud", "second-cloud"] {
      _ = try await replica.mutate(
        name: HarmonyMutationName.tunnelDeviceSave.rawValue,
        arguments: try ValueEncoder().encode(TunnelDeviceSave(
          device: device, name: "Cloud", platform: .linux, keyHash: "hash", at: Self.now(), cloud: true)))
      _ = try await harness.sync(replica)
    }
    let devices = try await harness.server.change { run in
      try await HarmonyRows(run).all(TunnelDeviceRecord.self, where: [.equals("owner", Self.owner)])
    }
    #expect(devices.filter(\.isCloud).map(\.device) == ["second-cloud"])
    let folders = try await harness.server.change { run in
      try await HarmonyRows(run).all(WorkFolderRecord.self, where: [.equals("owner", Self.owner)])
    }
    #expect(folders.filter { $0.device == nil }.count == 1)
    await harness.close()
  }

  @Test("the same API key on two computers is two logins, one per holder")
  func keyPerHolder() async throws {
    let harness = try await SyncHarness()
    try await Self.computers(harness)
    let replica = try await harness.replica(Self.owner)
    for device in [Self.cloud, Self.mac] {
      _ = try await replica.mutate(
        name: HarmonyMutationName.modelLoginKey.rawValue,
        arguments: try ValueEncoder().encode(ModelLoginKey(
          provider: .nvidiaNIM, apiKey: "nvapi-same", label: "", at: Self.now(), device: device)))
      _ = try await harness.sync(replica)
    }
    let logins = try await harness.server.change { run in
      try await HarmonyRows(run).all(ModelLoginRecord.self, where: [.equals("owner", Self.owner)])
    }
    #expect(Set(logins.compactMap(\.holder)) == [Self.cloud, Self.mac])
    #expect(Set(logins.map(\.login)).count == 2)
    await harness.close()
  }

  // MARK: The worker

  @Test("the Cloud worker makes, pauses, resumes and deletes the person's sandbox")
  func worker() async throws {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      try await HarmonyRows(run).save(AccountIdentityRecord(
        issuer: "alight", subject: "alight-ada", owner: Self.owner, linked: .new, created: 1))
    }
    let sandboxes = FakeSandboxes()
    let worker = CloudComputerWorker(
      server: harness.server, database: harness.database, sandboxes: sandboxes, alightIssuer: "alight",
      isResponsible: { true })
    let replica = try await harness.replica(Self.owner)
    func want(_ desired: CloudComputerDesire) async throws {
      _ = try await replica.mutate(
        name: HarmonyMutationName.cloudSet.rawValue,
        arguments: try ValueEncoder().encode(CloudComputerSet(desired: desired, at: Self.now())))
      _ = try await harness.sync(replica)
      await worker.pass()
    }

    try await want(.running)
    var record = try await harness.find(CloudComputerRecord.Key(owner: Self.owner))
    #expect(record?.state == .running)
    #expect(record?.work == CloudComputerRecord.settledWork)
    #expect(sandboxes.delegatedSubjects == ["alight-ada"])
    let sandbox = try #require(record?.sandbox)

    try await want(.paused)
    #expect(sandboxes.state(of: sandbox) == .paused)
    try await want(.running)
    #expect(sandboxes.state(of: sandbox) == .running)
    // Resuming reuses the sandbox: one per person.
    #expect(sandboxes.count == 1)

    try await want(.deleted)
    record = try await harness.find(CloudComputerRecord.Key(owner: Self.owner))
    #expect(record?.state == CloudComputerState.none)
    #expect(record?.sandbox == nil)
    #expect(sandboxes.count == 0)
    await harness.close()
  }

  @Test("a failed change is recorded with its reason and settles until asked again")
  func workerFailure() async throws {
    let harness = try await SyncHarness()
    // No Alight identity: the Cloud cannot be signed in, so it is not made.
    let sandboxes = FakeSandboxes()
    let worker = CloudComputerWorker(
      server: harness.server, database: harness.database, sandboxes: sandboxes, alightIssuer: nil,
      isResponsible: { true })
    try await harness.server.call(.cloudWant, CloudComputerWant(owner: Self.owner, at: Self.now()))
    await worker.pass()
    let record = try await harness.find(CloudComputerRecord.Key(owner: Self.owner))
    #expect(record?.state == .failed)
    #expect(record?.error?.isEmpty == false)
    #expect(record?.work == CloudComputerRecord.settledWork)
    #expect(sandboxes.count == 0)
    await harness.close()
  }
}

/// ACS Sandbox as the worker sees it, in memory.
final class FakeSandboxes: CloudSandboxes, Sendable {
  private let sandboxes = Mutex<[CloudSandbox]>([])
  private let delegations = Mutex<[String]>([])

  var count: Int { sandboxes.withLock { $0.count } }
  var delegatedSubjects: [String] { delegations.withLock { $0 } }
  func state(of id: String) -> CloudSandbox.State? { sandboxes.withLock { $0.first { $0.id == id }?.state } }

  func sandboxes(of subject: String) async throws -> [CloudSandbox] {
    sandboxes.withLock { $0.filter { $0.subject == subject } }
  }

  func create(subject: String, delegation: String?) async throws -> CloudSandbox {
    let made = CloudSandbox(id: "sbx-\(UUID().uuidString.prefix(8))", subject: subject, state: .running)
    sandboxes.withLock { $0.append(made) }
    return made
  }

  func pause(_ sandbox: String) async throws -> CloudSandbox { try set(sandbox, .paused) }
  func resume(_ sandbox: String) async throws -> CloudSandbox { try set(sandbox, .running) }

  func delete(_ sandbox: String) async throws {
    sandboxes.withLock { $0.removeAll { $0.id == sandbox } }
  }

  func delegation(for alightSubject: String) async throws -> String {
    delegations.withLock { $0.append(alightSubject) }
    return "adt1.test"
  }

  private func set(_ id: String, _ state: CloudSandbox.State) throws -> CloudSandbox {
    try sandboxes.withLock { all in
      guard let index = all.firstIndex(where: { $0.id == id }) else { throw CloudSandboxError.badAddress(id) }
      all[index].state = state
      return all[index]
    }
  }
}
