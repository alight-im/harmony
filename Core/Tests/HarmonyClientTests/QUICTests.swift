import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC
import Testing

/// The data layer over a real `SyncHost` and QUIC link on loopback.
@Suite("Over QUIC")
struct QUICTests {
  /// Run against a configured deployment to validate its actual QUIC certificate,
  /// ALPN negotiation and reachable sync listener without requiring a valid login.
  /// The deployment's address and trusted CA are supplied by the person running it.
  @Test("a configured deployment completes the QUIC TLS handshake", .timeLimit(.minutes(1)))
  func configuredDeploymentTLS() async throws {
    guard #available(anyAppleOS 27, *),
      let host = ProcessInfo.processInfo.environment["HARMONY_TEST_SYNC_HOST"],
      let ca = ProcessInfo.processInfo.environment["HARMONY_TEST_SYNC_CA"]
    else { return }
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-tls-\(UUID().uuidString)")
    defer {
      do {
        try FileManager.default.removeItem(at: directory)
      } catch {
        Issue.record("could not remove \(directory.path): \(error)")
      }
    }
    let replica = try await Replica.harmony(in: directory)
    let link = SyncLink(replica: replica)
    let port = Int(ProcessInfo.processInfo.environment["HARMONY_TEST_SYNC_PORT"] ?? "4433") ?? 4433
    let trust: SyncTrust = ca == "system" ? .systemRoots : .roots(path: ca)
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await link.run(host: host, port: port, credentials: .text("invalid-test-login"), trust: trust) }
      defer { group.cancelAll() }
      for await event in link.events {
        switch event {
        case .connected: return
        case .disconnected(let reason):
          Issue.record("TLS handshake failed: \(reason ?? "unknown")")
          return
        case .replica: continue
        }
      }
    }
  }
  @Test("a project saved through the connection reaches the server and the live query", .timeLimit(.minutes(1)))
  func loopback() async throws {
    guard #available(anyAppleOS 27, *) else { return }
    try await checkLoopback()
  }

  @available(anyAppleOS 27, *)
  private func checkLoopback() async throws {
    let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    // Resolve the same loopback family on both ends, including in IPv4-only containers.
    let loopback = "localhost"
    let certificate = SyncHostCertificate(
      serverName: loopback,
      chainPath: fixtures.appending(path: "loopback-chain.crt").path,
      privateKeyPath: fixtures.appending(path: "loopback-key-Internal").path
    )
    let trust = SyncTrust.roots(path: fixtures.appending(path: "loopback-root.crt").path)

    let root = FileManager.default.temporaryDirectory.appending(path: "harmony-quic-\(UUID().uuidString)")
    defer {
      do {
        try FileManager.default.removeItem(at: root)
      } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    for folder in ["server", "replica"] {
      try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
    }
    let database = try Database(directory: root.appending(path: "server"))
    try await HarmonySchema.install(into: await database.tables())
    let server = SyncServer(database: database, functions: try HarmonyFunctions.make()) { credentials in
      guard case .text("session-token") = credentials else { throw FunctionFailure.refused("sign in required") }
      return .text("ada")
    }
    let host = try await SyncHost.bind(server: server, address: loopback, port: 0, certificate: certificate)
    let replica = try await Replica.harmony(in: root.appending(path: "replica"))
    let connection = HarmonyConnection(
      replica: replica,
      tracking: try ConversationTracking(directory: root.appending(path: "replica")),
      transport: QUICSyncTransport(replica: replica, host: loopback, port: host.port, trust: trust),
      credentials: { "session-token" }
    )

    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { await host.run() }
      group.addTask { await connection.run() }
      defer { group.cancelAll() }
      try await connection.saveProject(ProjectSave(project: "p1", title: "Personal", at: 1_763_000_000_000))
      let projects = try await firstValue(of: connection.projects().values) { !$0.isEmpty }
      #expect(projects.map(\.title) == ["Personal"])
      #expect(await connection.currentState == .connected)
    }
  }
}
