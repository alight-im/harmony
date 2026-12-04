import Foundation
import HarmonyCore
import HarmonyWorker
import KwiftDB
import KwiftDBQUIC
import Testing

/// One member of an in-process replication group on loopback: its database,
/// its replicated server and its replication host.
struct GroupMember: Sendable {
  let id: String
  let database: Database
  let coordinator: ReplicationCoordinator
  let server: SyncServer
  let host: ReplicationHost

  /// Applies the group's log and serves its peers until cancelled.
  func serve() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await host.run() }
      group.addTask { await server.run() }
    }
  }
}

/// Builds replication groups on loopback with the fixtures' certificates.
enum ReplicatedGroup {
  static let secret = ReplicationSecret("worker test secret")

  /// Creates `count` members named `m1`, `m2`, ... under `root`, each server
  /// given `functions`, bound and not yet serving.
  static func members(count: Int, root: URL, functions: Functions) async throws -> [GroupMember] {
    let certificates = try await LoopbackCertificates.make(in: root.appending(path: "certificates"))
    let certificate = SyncHostCertificate(
      serverName: "localhost",
      chainPath: certificates.chain.path,
      privateKeyPath: certificates.privateKey.path
    )
    let trust = SyncTrust.roots(path: certificates.root.path)
    let ports = try (0..<count).map { _ in try reserveUDPPort() }
    let list = (0..<count).map { Member(id: "m\($0 + 1)", address: "localhost:\(ports[$0])") }

    var members: [GroupMember] = []
    for (index, member) in list.enumerated() {
      let directory = root.appending(path: member.id)
      let replication = directory.appending(path: "replication")
      try FileManager.default.createDirectory(at: replication, withIntermediateDirectories: true)
      let database = try Database(directory: directory.appending(path: "data"))
      try await HarmonySchema.install(into: await database.tables())
      let coordinator = try ReplicationCoordinator(
        group: try Group(members: list, me: member.id), database: database, replicationDirectory: replication
      )
      let server = SyncServer(database: database, functions: functions, replication: coordinator) { _ in
        throw FunctionFailure.refused("no clients in this group")
      }
      let host = try await ReplicationHost.bind(
        coordinator: coordinator, port: ports[index], certificate: certificate, trust: trust, secret: secret
      )
      members.append(GroupMember(id: member.id, database: database, coordinator: coordinator, server: server, host: host))
    }
    return members
  }

  /// Polls until exactly one member is the leader and every member agrees.
  static func awaitLeader(among members: [GroupMember]) async throws {
    try await Eventually.until("the group to elect one leader") {
      var leaders: [String] = []
      for member in members where await member.coordinator.status().role == .leader { leaders.append(member.id) }
      guard leaders.count == 1 else { return false }
      for member in members where await member.coordinator.status().leader != leaders[0] { return false }
      return true
    }
  }

  /// Finds a free UDP port by binding one and letting it go.
  private static func reserveUDPPort() throws -> Int {
    #if canImport(Glibc)
    let descriptor = socket(AF_INET6, Int32(SOCK_DGRAM.rawValue), 0)
    #else
    let descriptor = socket(AF_INET6, SOCK_DGRAM, 0)
    #endif
    guard descriptor >= 0 else { throw PortUnavailable() }
    defer { close(descriptor) }
    var address = sockaddr_in6()
    #if canImport(Darwin)
    address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    #endif
    address.sin6_family = sa_family_t(AF_INET6)
    address.sin6_addr = in6addr_any
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
    }
    var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
    let named = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
    }
    guard bound == 0, named == 0 else { throw PortUnavailable() }
    return Int(UInt16(bigEndian: address.sin6_port))
  }

  struct PortUnavailable: Error {}
}
