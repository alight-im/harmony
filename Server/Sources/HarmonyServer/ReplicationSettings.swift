import Foundation
import KwiftDB
import Logging

/// How this instance joins its replication group (KiraDB spec section 9),
/// read from the environment.
///
/// - `HARMONY_GROUP`: every member as `id=host:port`, comma separated, the
///   same list on every instance. `HARMONY_INSTANCE` names this one; its
///   port is where it listens for the others.
/// - `HARMONY_REPLICATION_SECRET`: the group's shared secret, 32+ characters.
/// - `HARMONY_REPLICATION_TRUST`: a PEM file of the roots the other members'
///   certificates chain to. Members present the server's TLS certificate.
///
/// Without `HARMONY_GROUP` the server runs alone.
struct ReplicationSettings: Sendable {
  var group: Group
  var port: Int
  var secret: String
  var trustPath: String

  static func load(from environment: [String: String], instance: String) throws -> ReplicationSettings? {
    guard let list = environment["HARMONY_GROUP"], !list.isEmpty else { return nil }
    var members: [Member] = []
    for entry in list.split(separator: ",") {
      let parts = entry.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2, !parts[0].isEmpty, port(of: parts[1]) != nil else {
        throw ConfigurationError.malformedGroup
      }
      members.append(Member(id: parts[0], address: parts[1]))
    }
    let group: Group
    do { group = try Group(members: members, me: instance) } catch {
      Logger(label: "harmony.configuration").error("HARMONY_GROUP refused", metadata: ["error": "\(error)"])
      throw ConfigurationError.groupWithoutInstance(instance)
    }
    guard let me = members.first(where: { $0.id == instance }), let port = port(of: me.address) else {
      throw ConfigurationError.groupWithoutInstance(instance)
    }
    guard let secret = environment["HARMONY_REPLICATION_SECRET"], secret.count >= 32 else {
      throw ConfigurationError.shortReplicationSecret
    }
    guard let trustPath = environment["HARMONY_REPLICATION_TRUST"], !trustPath.isEmpty else {
      throw ConfigurationError.missing("HARMONY_REPLICATION_TRUST")
    }
    return ReplicationSettings(group: group, port: port, secret: secret, trustPath: trustPath)
  }

  private static func port(of address: String) -> Int? {
    guard let colon = address.lastIndex(of: ":"), let port = Int(address[address.index(after: colon)...]),
          (1...65_535).contains(port) else { return nil }
    return port
  }
}
