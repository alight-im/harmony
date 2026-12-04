import AI
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

@testable import HarmonyWorker

/// harmonyd reads its keys from ACS Secrets at start and again on a timer.
@Suite("Server secrets")
struct ServerSecretsTests {
  /// ACS Secrets with an answer per secret name, which a test can change;
  /// every other name is not found. Keeps the requests it saw.
  actor FakeACS: HTTPTransport {
    private var answers: [String: (status: Int, body: String)]
    private(set) var requests: [URLRequest] = []

    init(_ answers: [String: (status: Int, body: String)]) {
      self.answers = answers
    }

    func answer(_ name: String, _ status: Int, _ body: String) {
      answers[name] = (status, body)
    }

    func open(_ request: URLRequest) async throws -> HTTPResponse {
      requests.append(request)
      let parts = request.url?.pathComponents ?? []
      let name = parts.count >= 2 ? parts[parts.count - 2] : ""
      let answer = answers[name] ?? (404, #"{"error":"secret \#(name) not found"}"#)
      let data = Data(answer.body.utf8)
      return HTTPResponse(
        head: HTTPResponseHead(status: answer.status),
        body: AsyncThrowingStream { $0.yield(data); $0.finish() })
    }
  }

  let credential = ["ACS_VAULT_URL": "https://acs.example", "ACS_VAULT_TOKEN": "vault-token"]

  @Test func secretsComeFromACSByTheirFixedNamesAsListsOfKeys() async throws {
    let acs = FakeACS([
      "harmony-parallel-api-key": (200, "parallel-new\n\n  parallel-old  \n"),
      "harmony-openrouter-key": (200, "openrouter-only"),
    ])
    var environment = credential
    environment["HARMONY_DATA_DIRECTORY"] = "/data"
    let resolved = try await ServerSecrets.resolve(environment, transport: acs)
    #expect(resolved.keys.keys(of: .parallel).keys == ["parallel-new", "parallel-old"])
    #expect(resolved.keys.keys(of: .openRouter).keys == ["openrouter-only"])
    #expect(resolved.keys.keys(of: .accountTokens).isEmpty)
    // The configuration sees the newest key, and only whether one is set.
    #expect(resolved.environment["PARALLEL_API_KEY"] == "parallel-new")
    #expect(resolved.environment["HARMONY_ACCOUNT_TOKENS"] == nil)
    #expect(resolved.environment["HARMONY_DATA_DIRECTORY"] == "/data")
    #expect(resolved.reload != nil)
    let requests = await acs.requests
    #expect(requests.count == ServerSecret.all.count)
    #expect(requests.first?.url?.absoluteString == "https://acs.example/v1/secrets/harmony-parallel-api-key/value")
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer vault-token" })
  }

  @Test func aSecretLeftInTheEnvironmentIsNotAFallback() async throws {
    var environment = credential
    environment["PARALLEL_API_KEY"] = "stale-env-value"
    let resolved = try await ServerSecrets.resolve(environment, transport: FakeACS([:]))
    #expect(resolved.environment["PARALLEL_API_KEY"] == nil)
    #expect(resolved.keys.keys(of: .parallel).isEmpty)
  }

  @Test func aDisabledOrEmptySecretHasNoKeys() async throws {
    let acs = FakeACS([
      "harmony-parallel-api-key": (409, #"{"error":"secret sec-1 is disabled"}"#),
      "harmony-openrouter-key": (200, "  \n"),
    ])
    let resolved = try await ServerSecrets.resolve(credential, transport: acs)
    #expect(resolved.environment["PARALLEL_API_KEY"] == nil)
    #expect(resolved.environment["HARMONY_OPENROUTER_KEY"] == nil)
    #expect(resolved.keys.keys(of: .openRouter).isEmpty)
  }

  @Test func aFailedReadStopsTheStartWithACSsWords() async throws {
    let acs = FakeACS(["harmony-parallel-api-key": (403, #"{"error":"not allowed secrets:GetValue"}"#)])
    await #expect(
      throws: ServerSecretsError.refused(
        name: "harmony-parallel-api-key", status: 403, message: #"{"error":"not allowed secrets:GetValue"}"#)
    ) {
      try await ServerSecrets.resolve(credential, transport: acs)
    }
  }

  @Test func readingFromACSNeedsItsCredential() async throws {
    await #expect(throws: ServerSecretsError.missingCredential("ACS_VAULT_TOKEN")) {
      try await ServerSecrets.resolve(["ACS_VAULT_URL": "https://acs.example"], transport: FakeACS([:]))
    }
  }

  @Test func localDevelopmentReadsTheEnvironmentOnlyWhenAsked() async throws {
    let acs = FakeACS([:])
    let environment = ["HARMONY_SECRETS_FROM": "environment", "PARALLEL_API_KEY": "local-new\nlocal-old"]
    let resolved = try await ServerSecrets.resolve(environment, transport: acs)
    #expect(resolved.keys.keys(of: .parallel).keys == ["local-new", "local-old"])
    #expect(resolved.environment["PARALLEL_API_KEY"] == "local-new")
    #expect(resolved.reload == nil)
    #expect(await acs.requests.isEmpty)
    await #expect(throws: ServerSecretsError.invalidSource("env")) {
      try await ServerSecrets.resolve(["HARMONY_SECRETS_FROM": "env"], transport: acs)
    }
  }

  @Test func theReloadPicksUpAnAddedKeyAndARemovedOne() async throws {
    let acs = FakeACS(["harmony-parallel-api-key": (200, "parallel-old")])
    let resolved = try await ServerSecrets.resolve(credential, transport: acs)
    let reload = try #require(resolved.reload)

    await acs.answer("harmony-parallel-api-key", 200, "parallel-new\nparallel-old\n")
    await reload.reload()
    #expect(resolved.keys.keys(of: .parallel).keys == ["parallel-new", "parallel-old"])

    await acs.answer("harmony-parallel-api-key", 200, "parallel-new\n")
    await reload.reload()
    #expect(resolved.keys.keys(of: .parallel).keys == ["parallel-new"])
  }

  @Test func aFailedReloadKeepsTheLastGoodKeys() async throws {
    let acs = FakeACS([
      "harmony-parallel-api-key": (200, "parallel-new\nparallel-old"),
      "harmony-openrouter-key": (200, "openrouter-old"),
    ])
    let resolved = try await ServerSecrets.resolve(credential, transport: acs)
    let reload = try #require(resolved.reload)

    await acs.answer("harmony-parallel-api-key", 503, #"{"error":"control plane unavailable"}"#)
    await acs.answer("harmony-openrouter-key", 200, "openrouter-new\nopenrouter-old")
    await reload.reload()
    #expect(resolved.keys.keys(of: .parallel).keys == ["parallel-new", "parallel-old"])
    // One secret failing does not hold back the others.
    #expect(resolved.keys.keys(of: .openRouter).keys == ["openrouter-new", "openrouter-old"])
  }
}
