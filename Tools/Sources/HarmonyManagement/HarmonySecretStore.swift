import ACSSDK
import Foundation

/// harmonyd's secrets in ACS Secrets (`v1/secrets`), for `harmony server
/// secrets`. Each secret's value is a list of keys, one per line, newest
/// first (``HarmonySecretKeys``): the store lists the keys by fingerprint,
/// adds a key at the top and removes one by fingerprint, writing the whole
/// list back as a new ACS version each time.
///
/// Keys are read into memory only to work out fingerprints and the new list;
/// the store never prints, logs or saves one. It acts with the operator's ACS
/// credential, not the box's: harmonyd's own key only needs to read.
public struct HarmonySecretStore: Sendable {
  private let acs: ACS

  /// The longest value ACS stores.
  static let maximumValueBytes = 64 << 10

  /// A store over the ACS client `acs`.
  public init(acs: ACS) {
    self.acs = acs
  }

  /// The production ACS entry point, where the commands act unless told
  /// otherwise.
  public static let defaultAddress = AlightDeployment.production.entryPoint

  /// A store on the control plane at `address`, authenticating with `token`.
  public static func connect(address: String, token: String) throws -> HarmonySecretStore {
    guard !token.isEmpty else { throw HarmonySecretError.missingToken }
    guard let url = URL(string: address), url.host() != nil else { throw HarmonySecretError.invalidAddress(address) }
    return HarmonySecretStore(acs: ACS(endpoint: url, bearer: { token }))
  }

  /// A store on the control plane at `address`, authenticating with the
  /// bearer `bearer` answers before each request (a session exchanged from
  /// the computer's Alight Account).
  public static func connect(address: String, bearer: @escaping @Sendable () async throws -> String) throws
    -> HarmonySecretStore
  {
    guard let url = URL(string: address), url.host() != nil else { throw HarmonySecretError.invalidAddress(address) }
    return HarmonySecretStore(acs: ACS(endpoint: url, bearer: bearer))
  }

  /// Every secret harmonyd reads, with its keys' fingerprints.
  public func list() async throws -> [HarmonySecretStatus] {
    var statuses: [HarmonySecretStatus] = []
    for secret in HarmonySecret.all {
      statuses.append(try await status(of: secret))
    }
    return statuses
  }

  /// `secret` with its keys' fingerprints.
  public func status(of secret: HarmonySecret) async throws -> HarmonySecretStatus {
    guard let record = try await record(of: secret) else {
      return HarmonySecretStatus(variable: secret.variable, name: secret.name, state: .notSet, version: nil, keys: [])
    }
    guard !record.disabled else {
      return HarmonySecretStatus(
        variable: secret.variable, name: secret.name, state: .disabled, version: record.versions.last?.version, keys: [])
    }
    let keys = try await keys(of: record, secret: secret)
    return HarmonySecretStatus(
      variable: secret.variable, name: secret.name, state: .set, version: record.versions.last?.version,
      keys: keys.fingerprints)
  }

  /// Puts `key` first in `secret`'s list and writes the list back, creating
  /// the secret when ACS has none. A key already in the list moves to the
  /// top. Answers the secret as written.
  @discardableResult
  public func add(_ secret: HarmonySecret, key: String) async throws -> HarmonySecretStatus {
    let key = key.trimmingCharacters(in: .whitespaces)
    guard !key.isEmpty else { throw HarmonySecretError.invalidValue("is empty") }
    guard !key.contains(where: \.isNewline) else { throw HarmonySecretError.invalidValue("has more than one line") }
    guard let record = try await record(of: secret) else {
      return try await write(HarmonySecretKeys([key]), to: secret, record: nil)
    }
    guard !record.disabled else { throw HarmonySecretError.disabled(secret.name) }
    let current = try await keys(of: record, secret: secret)
    return try await write(HarmonySecretKeys([key] + current.keys), to: secret, record: record)
  }

  /// Drops the key with `fingerprint` from `secret`'s list and writes the
  /// rest back. Removing the last key deletes the secret, and only with
  /// `deletingSecret`. Answers the secret as left.
  @discardableResult
  public func remove(_ secret: HarmonySecret, fingerprint: String, deletingSecret: Bool) async throws
    -> HarmonySecretStatus
  {
    let fingerprint = fingerprint.lowercased()
    guard let record = try await record(of: secret) else { throw HarmonySecretError.notSet(secret.name) }
    guard !record.disabled else { throw HarmonySecretError.disabled(secret.name) }
    let current = try await keys(of: record, secret: secret)
    let matching = current.keys.filter { HarmonySecretKeys.fingerprint(of: $0) == fingerprint }
    guard !matching.isEmpty else { throw HarmonySecretError.noSuchKey(secret.name, fingerprint: fingerprint) }
    guard matching.count == 1 else { throw HarmonySecretError.ambiguousKey(secret.name, fingerprint: fingerprint) }
    let rest = HarmonySecretKeys(current.keys.filter { HarmonySecretKeys.fingerprint(of: $0) != fingerprint })
    guard rest.keys.isEmpty else { return try await write(rest, to: secret, record: record) }
    guard deletingSecret else { throw HarmonySecretError.lastKey(secret.name, fingerprint: fingerprint) }
    let (status, data) = try await acs.raw("DELETE", "v1/secrets/\(record.id)")
    guard (200 ..< 300).contains(status) else {
      throw HarmonySecretError.refused("deleting \(secret.name)", status: status, message: Self.message(data))
    }
    return HarmonySecretStatus(variable: secret.variable, name: secret.name, state: .notSet, version: nil, keys: [])
  }

  /// Writes `keys` as `secret`'s new value: a new version of `record`, or a
  /// new secret when there is none.
  private func write(_ keys: HarmonySecretKeys, to secret: HarmonySecret, record: ACSSecretRecord?) async throws
    -> HarmonySecretStatus
  {
    let value = keys.value
    guard value.utf8.count <= Self.maximumValueBytes else {
      throw HarmonySecretError.invalidValue("makes \(secret.name) longer than ACS's 64 KiB")
    }
    let written: ACSSecretRecord
    if let record {
      written = try await send(
        "POST", "v1/secrets/\(record.id)/versions", body: ["value": value], expecting: ACSSecretRecord.self,
        what: "writing \(secret.name)")
    } else {
      written = try await send(
        "POST", "v1/secrets", body: ["name": secret.name, "value": value], expecting: ACSSecretRecord.self,
        what: "creating \(secret.name)")
    }
    return HarmonySecretStatus(
      variable: secret.variable, name: secret.name, state: .set, version: written.versions.last?.version,
      keys: keys.fingerprints)
  }

  /// The keys the newest version of `record` holds, read into memory only.
  private func keys(of record: ACSSecretRecord, secret: HarmonySecret) async throws -> HarmonySecretKeys {
    let (status, data) = try await acs.raw("GET", "v1/secrets/\(record.id)/value")
    if status == 409 { throw HarmonySecretError.disabled(secret.name) }
    guard (200 ..< 300).contains(status) else {
      throw HarmonySecretError.refused("reading \(secret.name)", status: status, message: Self.message(data))
    }
    guard let text = String(data: data, encoding: .utf8) else { throw HarmonySecretError.notText(secret.name) }
    return HarmonySecretKeys(parsing: text)
  }

  /// The secret's metadata, or nil when ACS has none of that name.
  func record(of secret: HarmonySecret) async throws -> ACSSecretRecord? {
    let (status, data) = try await acs.raw("GET", "v1/secrets/\(secret.name)")
    if status == 404 { return nil }
    guard (200 ..< 300).contains(status) else {
      throw HarmonySecretError.refused("reading \(secret.name)", status: status, message: Self.message(data))
    }
    return try JSONDecoder().decode(ACSSecretRecord.self, from: data)
  }

  /// Sends a JSON `body` and decodes the answer.
  private func send<Body: Encodable, Answer: Decodable>(
    _ method: String, _ path: String, body: Body, expecting: Answer.Type, what: String
  ) async throws -> Answer {
    let (status, data) = try await acs.raw(method, path, body: try JSONEncoder().encode(body), contentType: "application/json")
    guard (200 ..< 300).contains(status) else {
      throw HarmonySecretError.refused(what, status: status, message: Self.message(data))
    }
    return try JSONDecoder().decode(Answer.self, from: data)
  }

  /// ACS's words in an error answer, cut short. An error answer never holds
  /// a value.
  private static func message(_ data: Data) -> String {
    String(decoding: data.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
