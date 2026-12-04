import AlightAccountOutsiderFramework
import AlightAccountSessions
import HarmonyManagement

/// The sign-ins Alight Account keeps for this process (`~/.alight` for a
/// command-line tool, which `harmony` in a sandbox is).
struct AlightSandboxIdentityStore: SandboxIdentityStore {
  let sessions: AlightAccountSessions

  func accounts() throws -> [String] { try sessions.index().accounts.map(\.id) }

  func add(_ answer: AlightTokenAnswer, origin: String, client: String, device: String) async throws -> String {
    try await sessions.add(answer, origin: origin, client: client, device: device).id
  }
}

