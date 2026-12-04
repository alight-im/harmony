import AlightAccountOutsiderFramework
import Foundation
import HarmonyManagement
import Kten
import Synchronization
import Testing

/// A Cloud sandbox signs in with the delegated identity ACS gives it, stored
/// once through Alight Account's own sign-ins, which keep it in `~/.alight`
/// (docs/DATA.md, Where a conversation works; Infrastructure: Sandbox,
/// Identity inside a sandbox).
@Suite("Cloud identity")
struct CloudIdentityTests {
  /// Alight Account's sign-ins of the process, in memory.
  final class Store: SandboxIdentityStore {
    struct Added: Equatable {
      var answer: AlightTokenAnswer
      var origin: String
      var client: String
      var device: String
    }

    private let state: Mutex<(accounts: [String], added: [Added])>
    init(accounts: [String] = []) { state = Mutex((accounts, [])) }

    var added: [Added] { state.withLock { $0.added } }

    func accounts() throws -> [String] { state.withLock { $0.accounts } }

    func add(_ answer: AlightTokenAnswer, origin: String, client: String, device: String) async throws -> String {
      state.withLock {
        $0.added.append(Added(answer: answer, origin: origin, client: client, device: device))
        $0.accounts.append("acct-1")
      }
      return "acct-1"
    }
  }

  static let grant = SandboxIdentityGrant(
    origin: "https://alight.test", client: "harmony", device: "ACS Sandbox sbx-1", accessToken: "atk1.access",
    expiresIn: 900, refreshToken: "refresh", session: "as-1")

  /// The grant as ACS puts it in the sandbox: Kten, base64url, no padding.
  static func environment(_ grant: SandboxIdentityGrant) throws -> [String: String] {
    let text = try KtenEncoder().encode(grant).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    return [SandboxIdentityGrant.variable: text]
  }

  @Test("a sandbox's identity is stored once, as the sign-in Alight Account answered")
  func adopts() async throws {
    let store = Store()
    let environment = try Self.environment(Self.grant)

    #expect(try await SandboxIdentityAdoption.adopt(from: environment, into: store) == "acct-1")
    #expect(store.added == [Store.Added(
      answer: Self.grant.answer, origin: Self.grant.origin, client: Self.grant.client, device: Self.grant.device)])
    // A restart finds the account signed in and leaves its rotated tokens alone.
    #expect(try await SandboxIdentityAdoption.adopt(from: environment, into: store) == nil)
    #expect(store.added.count == 1)
  }

  @Test("a process with no identity, or one already signed in, changes nothing")
  func leavesAlone() async throws {
    let store = Store()
    #expect(try await SandboxIdentityAdoption.adopt(from: [:], into: store) == nil)
    let signedIn = Store(accounts: ["someone"])
    #expect(try await SandboxIdentityAdoption.adopt(from: try Self.environment(Self.grant), into: signedIn) == nil)
    #expect(store.added.isEmpty && signedIn.added.isEmpty)
  }

  @Test("an identity that does not decode is refused, not ignored")
  func refusesGarbage() async throws {
    await #expect(throws: CloudIdentityFailure.self) {
      try await SandboxIdentityAdoption.adopt(from: [SandboxIdentityGrant.variable: "not kten"], into: Store())
    }
  }
}
