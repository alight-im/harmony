import ACSSDK
import Foundation
import HarmonyManagement
import Testing

/// `harmony server secrets` keeps each of harmonyd's secrets in ACS Secrets
/// as a list of keys, newest first, shown only by fingerprint.
@Suite("Harmony secrets")
struct HarmonySecretStoreTests {
  /// One request ACS saw: its method, path and JSON body.
  struct Request: Sendable, Equatable {
    var method: String
    var path: String
    var body: String?
  }

  /// A secret the fake holds: its id, whether it is disabled, and its
  /// versions' values, oldest first.
  struct Stored: Sendable {
    var id: String
    var disabled = false
    var values: [String]
  }

  /// The JSON body of a create or a new version.
  struct Sent: Decodable {
    var name: String?
    var value: String?
  }

  /// ACS Secrets holding secrets by name; keeps what it was asked.
  actor FakeACS {
    var secrets: [String: Stored]
    private(set) var requests: [Request] = []

    init(_ secrets: [String: Stored]) {
      self.secrets = secrets
    }

    /// The newest value of the secret `name`.
    func value(of name: String) -> String? {
      secrets[name]?.values.last
    }

    func answer(_ method: String, _ path: String, _ body: Data?) throws -> (Int, Data) {
      requests.append(Request(method: method, path: path, body: body.map { String(decoding: $0, as: UTF8.self) }))
      let parts = path.split(separator: "/").map(String.init)
      let sent = try body.map { try JSONDecoder().decode(Sent.self, from: $0) }
      let byID = parts.count > 2 ? secrets.first(where: { $0.value.id == parts[2] })?.key : nil
      switch (method, parts.count) {
      case ("GET", 3):
        guard let stored = secrets[parts[2]] else { return (404, Data(#"{"error":"not found"}"#.utf8)) }
        return (200, Self.record(stored))
      case ("GET", 4) where parts[3] == "value":
        guard let name = byID, let stored = secrets[name] else { return (404, Data()) }
        if stored.disabled { return (409, Data(#"{"error":"disabled"}"#.utf8)) }
        return (200, Data((stored.values.last ?? "").utf8))
      case ("POST", 2):
        let stored = Stored(id: "sec-new", values: [sent?.value ?? ""])
        secrets[sent?.name ?? ""] = stored
        return (201, Self.record(stored))
      case ("POST", 4) where parts[3] == "versions":
        guard let name = byID, var stored = secrets[name] else { return (404, Data()) }
        stored.values.append(sent?.value ?? "")
        secrets[name] = stored
        return (200, Self.record(stored))
      case ("DELETE", 3):
        guard let name = byID else { return (404, Data()) }
        secrets[name] = nil
        return (204, Data())
      default:
        return (400, Data(#"{"error":"unexpected"}"#.utf8))
      }
    }

    /// ACS's metadata for `stored`, sealed payloads blanked.
    static func record(_ stored: Stored) -> Data {
      let versions = stored.values.indices.map { #"{"version":\#($0 + 1),"sealed":"","at":"2026-12-16T10:00:00Z"}"# }
      return Data(
        #"{"id":"\#(stored.id)","name":"n","project":"p","region":"r","disabled":\#(stored.disabled),"versions":[\#(versions.joined(separator: ","))]}"#
          .utf8)
    }

    /// The store over this fake.
    nonisolated func store() -> HarmonySecretStore {
      HarmonySecretStore(acs: ACS(transport: { method, path, _, body in try await self.answer(method, path, body) }))
    }
  }

  func fingerprint(_ key: String) -> String { HarmonySecretKeys.fingerprint(of: key) }

  @Test func theListShowsKeysByFingerprintOnly() async throws {
    let acs = FakeACS([
      "harmony-parallel-api-key": Stored(id: "sec-1", values: ["old-key", "new-key\nold-key\n"]),
      "harmony-openrouter-key": Stored(id: "sec-2", disabled: true, values: ["revoked"]),
    ])
    let statuses = try await acs.store().list()
    #expect(statuses.map(\.variable) == HarmonySecret.all.map(\.variable))
    #expect(statuses[0].state == .set)
    #expect(statuses[0].version == 2)
    #expect(statuses[0].keys == [fingerprint("new-key"), fingerprint("old-key")])
    #expect(statuses[1].state == .disabled)
    #expect(statuses[1].keys.isEmpty)
    #expect(statuses[2].state == .notSet)
    let shown = String(decoding: try JSONEncoder().encode(statuses), as: UTF8.self) + statuses.map(\.line).joined()
    #expect(!shown.contains("new-key") && !shown.contains("old-key") && !shown.contains("revoked"))
  }

  @Test func addingToANewSecretCreatesIt() async throws {
    let acs = FakeACS([:])
    let written = try await acs.store().add(try HarmonySecret.named("PARALLEL_API_KEY"), key: "first-key")
    #expect(written.keys == [fingerprint("first-key")])
    #expect(written.version == 1)
    #expect(await acs.value(of: "harmony-parallel-api-key") == "first-key")
    #expect(await acs.requests.last?.path == "v1/secrets")
  }

  @Test func addingPutsTheKeyFirstAsANewVersion() async throws {
    let acs = FakeACS(["harmony-openrouter-key": Stored(id: "sec-2", values: ["old-key"])])
    let written = try await acs.store().add(try HarmonySecret.named("harmony-openrouter-key"), key: "new-key")
    #expect(written.keys == [fingerprint("new-key"), fingerprint("old-key")])
    #expect(written.version == 2)
    #expect(await acs.value(of: "harmony-openrouter-key") == "new-key\nold-key")
    #expect(
      await acs.requests.map(\.path)
        == ["v1/secrets/harmony-openrouter-key", "v1/secrets/sec-2/value", "v1/secrets/sec-2/versions"])
  }

  @Test func aKeyMustBeOneNonEmptyLine() async throws {
    let store = FakeACS([:]).store()
    let secret = try HarmonySecret.named("PARALLEL_API_KEY")
    await #expect(throws: HarmonySecretError.invalidValue("is empty")) { try await store.add(secret, key: " ") }
    await #expect(throws: HarmonySecretError.invalidValue("has more than one line")) {
      try await store.add(secret, key: "a\nb")
    }
  }

  @Test func removingAKeyWritesTheRestBack() async throws {
    let acs = FakeACS(["harmony-account-tokens": Stored(id: "sec-3", values: ["new-line\nold-line"])])
    let secret = try HarmonySecret.named("HARMONY_ACCOUNT_TOKENS")
    let left = try await acs.store().remove(
      secret, fingerprint: fingerprint("old-line").uppercased(), deletingSecret: false)
    #expect(left.keys == [fingerprint("new-line")])
    #expect(await acs.value(of: "harmony-account-tokens") == "new-line")
  }

  @Test func removingTheLastKeyDeletesTheSecretOnlyWhenAsked() async throws {
    let acs = FakeACS(["harmony-account-tokens": Stored(id: "sec-3", values: ["only-line"])])
    let secret = try HarmonySecret.named("HARMONY_ACCOUNT_TOKENS")
    let only = fingerprint("only-line")
    await #expect(throws: HarmonySecretError.lastKey("harmony-account-tokens", fingerprint: only)) {
      try await acs.store().remove(secret, fingerprint: only, deletingSecret: false)
    }
    #expect(await acs.value(of: "harmony-account-tokens") == "only-line")
    let left = try await acs.store().remove(secret, fingerprint: only, deletingSecret: true)
    #expect(left.state == .notSet)
    #expect(await acs.requests.last == Request(method: "DELETE", path: "v1/secrets/sec-3", body: nil))
  }

  @Test func anUnknownKeyOrADisabledSecretIsRefused() async throws {
    let acs = FakeACS([
      "harmony-parallel-api-key": Stored(id: "sec-1", values: ["key"]),
      "harmony-openrouter-key": Stored(id: "sec-2", disabled: true, values: ["key"]),
    ])
    await #expect(throws: HarmonySecretError.noSuchKey("harmony-parallel-api-key", fingerprint: "00000000")) {
      try await acs.store().remove(
        try HarmonySecret.named("PARALLEL_API_KEY"), fingerprint: "00000000", deletingSecret: true)
    }
    await #expect(throws: HarmonySecretError.disabled("harmony-openrouter-key")) {
      try await acs.store().add(try HarmonySecret.named("HARMONY_OPENROUTER_KEY"), key: "new-key")
    }
  }

  @Test func fingerprintsMatchTheServers() {
    // SHA-256 of "abc" is ba7816bf…, as harmonyd's SecretKeys logs it.
    #expect(HarmonySecretKeys.fingerprint(of: "abc") == "ba7816bf")
  }

  @Test func onlyHarmonydsSecretsAreNamed() {
    #expect(throws: HarmonySecretError.unknown("HARMONY_DATA_DIRECTORY")) {
      try HarmonySecret.named("HARMONY_DATA_DIRECTORY")
    }
  }
}
