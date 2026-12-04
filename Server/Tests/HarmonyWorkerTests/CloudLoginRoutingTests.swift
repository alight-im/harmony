import Foundation
import HarmonyCore
import Testing

@testable import HarmonyWorker

/// A conversation on Cloud has its model requests sent by the person's own
/// machine that holds the login, never by Cloud with a copied token
/// (docs/DATA.md, Model logins).
@Suite("Cloud login routing")
struct CloudLoginRoutingTests {
  static let owner = "ada"
  static let now: Int64 = 10_000_000

  static func device(_ id: String, name: String, seen: Int64?, cloud: Bool = false) -> TunnelDeviceRecord {
    TunnelDeviceRecord(
      owner: owner, device: id, name: name, platform: cloud ? .linux : .macOS, keyHash: "hash", seen: seen,
      created: 1, cloud: cloud ? true : nil)
  }

  static let studio = device("studio", name: "Studio", seen: now - 1_000)
  static let laptop = device("laptop", name: "Laptop", seen: now - 5_000)

  static func login(_ id: String, holder: String?, provider: ModelLoginProvider = .claude) -> ModelLoginRecord {
    ModelLoginRecord(
      owner: owner, login: id, provider: provider, email: "\(id)@example.com", order: 0, access: "a", refresh: "r",
      expires: 2_000, created: 1_000, updated: 1_000, holder: holder)
  }

  static func conversation(device: String? = nil, logins: [ConversationLogin]? = nil) -> ConversationRecord {
    var record = ConversationRecord(owner: owner, conversation: "c1", title: "Chat", device: device, created: 1, updated: 1)
    record.logins = logins
    return record
  }

  static let cloudDevice = Self.device("cloud", name: "Cloud", seen: now, cloud: true)

  // MARK: Cloud sends through a holder

  @Test("Cloud holding no Claude login sends through the machine that holds one")
  func cloudSendsThroughHolder() {
    let route = ModelLoginRoute.of(
      Self.conversation(), provider: .claude, logins: [Self.login("mine", holder: Self.studio.device)],
      devices: [Self.cloudDevice, Self.studio], offersCloud: true, now: Self.now)
    #expect(route == .through(.device("studio", name: "Studio")))
    // The machine uses only the logins it holds.
    #expect(
      ModelLoginHolding.eligible([Self.login("mine", holder: "studio")], on: .device("studio", name: "Studio"))
        .map(\.login) == ["mine"])
  }

  @Test("Cloud's own login keeps Cloud the sender")
  func cloudKeepsItsOwnLogin() {
    let route = ModelLoginRoute.of(
      Self.conversation(), provider: .claude,
      logins: [Self.login("cloud-login", holder: "cloud"), Self.login("mine", holder: "studio")],
      devices: [Self.cloudDevice, Self.studio], offersCloud: true, now: Self.now)
    #expect(route == .through(.cloud(device: "cloud")))
  }

  @Test("the machine that last served the conversation is chosen while it holds the login and is online")
  func lastUsedHolderFirst() {
    let logins = [Self.login("on-studio", holder: "studio"), Self.login("on-laptop", holder: "laptop")]
    let devices = [Self.cloudDevice, Self.studio, Self.laptop]
    let used = Self.conversation(logins: [ConversationLogin(provider: .claude, login: "on-laptop")])
    #expect(
      ModelLoginRoute.of(used, provider: .claude, logins: logins, devices: devices, offersCloud: true, now: Self.now)
        == .through(.device("laptop", name: "Laptop")))
    // With no history, the holder seen most recently.
    #expect(
      ModelLoginRoute.of(
        Self.conversation(), provider: .claude, logins: logins, devices: devices, offersCloud: true, now: Self.now)
        == .through(.device("studio", name: "Studio")))
    // The last one offline: the online holder.
    let laptopAsleep = Self.device("laptop", name: "Laptop", seen: Self.now - 600_000)
    #expect(
      ModelLoginRoute.of(
        used, provider: .claude, logins: logins, devices: [Self.cloudDevice, Self.studio, laptopAsleep],
        offersCloud: true, now: Self.now) == .through(.device("studio", name: "Studio")))
  }

  @Test("with every holder offline the reply names them; with none, it says no computer holds one")
  func offlineAndMissingHolders() {
    let asleep = Self.device("studio", name: "Studio", seen: Self.now - 600_000)
    let laptopAsleep = Self.device("laptop", name: "Laptop", seen: Self.now - 900_000)
    let route = ModelLoginRoute.of(
      Self.conversation(), provider: .claude,
      logins: [Self.login("a", holder: "studio"), Self.login("b", holder: "laptop")],
      devices: [Self.cloudDevice, asleep, laptopAsleep], offersCloud: true, now: Self.now)
    #expect(route == .holdersOffline(["Studio", "Laptop"]))
    #expect(
      ModelLoginSender.holdersOffline(.claude, names: ["Studio", "Laptop"])
        == "Your Claude login is on Studio and Laptop, which are offline: model requests go through the computer "
        + "that holds the login. Open Harmony on one of them, or check its tunnel.")

    let none = ModelLoginRoute.of(
      Self.conversation(), provider: .claude, logins: [Self.login("other", holder: "studio", provider: .openai)],
      devices: [Self.cloudDevice, Self.studio], offersCloud: true, now: Self.now)
    #expect(none == .noHolder(cloud: true))
  }

  @Test("a conversation on a machine goes through that machine, as before")
  func machineConversation() {
    let route = ModelLoginRoute.of(
      Self.conversation(device: "laptop"), provider: .claude, logins: [Self.login("mine", holder: "studio")],
      devices: [Self.cloudDevice, Self.studio, Self.laptop], offersCloud: true, now: Self.now)
    #expect(route == .through(.device("laptop", name: "Laptop")))
  }

  // MARK: A server without Cloud computers

  @Test("without Cloud computers, even a login Cloud holds is not used there")
  func noCloudServerNeverSendsFromCloud() {
    let route = ModelLoginRoute.of(
      Self.conversation(), provider: .claude,
      logins: [Self.login("cloud-login", holder: "cloud"), Self.login("mine", holder: "studio")],
      devices: [Self.cloudDevice, Self.studio], offersCloud: false, now: Self.now)
    #expect(route == .through(.device("studio", name: "Studio")))
    #expect(
      ModelLoginRoute.of(
        Self.conversation(), provider: .claude, logins: [Self.login("cloud-login", holder: "cloud")],
        devices: [Self.cloudDevice, Self.studio], offersCloud: false, now: Self.now) == .noHolder(cloud: false))
  }
}
