import Foundation
import HarmonyHSR
import Testing

/// Calls `on:` another machine (PLUGIN_ARCHITECTURE.md, Calls on another
/// machine): the router hands them to its relay without `on`, runs calls
/// on its own machine itself, and the target serves the forwarded request.
@Suite("HSR calls on another machine")
struct HSRCallForwardingTests {
  @Test("a call on another machine goes to the relay, which answers it")
  func forwardsToRelay() throws {
    let folder = try temporaryFolder()
    defer { remove(folder) }
    let target = try temporaryFolder()
    defer { remove(target) }
    try HSRFileSystem(root: target).write("on the other machine\n", to: "Notes.md")
    // The target's host, with no relay: a forwarded call runs there.
    let remote = HSRCapabilityRouter(workFolder: target, timeoutSeconds: 5, localMachine: "remote")
    let local = HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: 5,
      relay: { machine, request in
        #expect(machine == "remote")
        return remote.respond(to: request)
      },
      localMachine: "here")

    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "files.read", payload: try JSONEncoder().encode(["path": "Notes.md"]),
      appID: nil, on: "remote")
    let answer = try HSRRemoteCall.payload(of: local.respond(to: request))
    #expect(try JSONDecoder().decode(String.self, from: answer) == "on the other machine\n")
  }

  @Test("a call on this machine runs here")
  func runsLocally() throws {
    let folder = try temporaryFolder()
    defer { remove(folder) }
    try HSRFileSystem(root: folder).write("here\n", to: "Notes.md")
    let router = HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: 5,
      relay: { _, _ in
        Issue.record("a call on this machine was forwarded")
        return Data()
      },
      localMachine: "here")
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "files.read", payload: try JSONEncoder().encode(["path": "Notes.md"]),
      appID: nil, on: "here")
    let answer = try HSRRemoteCall.payload(of: router.respond(to: request))
    #expect(try JSONDecoder().decode(String.self, from: answer) == "here\n")
  }

  @Test("a forwarded call reaching a host that cannot forward fails with a reason")
  func refusesWithoutRelay() throws {
    let folder = try temporaryFolder()
    defer { remove(folder) }
    let router = HSRCapabilityRouter(workFolder: folder, timeoutSeconds: 5, localMachine: "here")
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "files.read", payload: try JSONEncoder().encode(["path": "Notes.md"]),
      appID: nil, on: "elsewhere")
    #expect(throws: HSRPluginCallError.failed("This computer cannot send calls to machine elsewhere.")) {
      try HSRRemoteCall.payload(of: router.respond(to: request))
    }
  }

  private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "hsr-forwarding-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  private func remove(_ folder: URL) {
    do { try FileManager.default.removeItem(at: folder) } catch {
      Issue.record("could not remove \(folder.path): \(error)")
    }
  }
}
