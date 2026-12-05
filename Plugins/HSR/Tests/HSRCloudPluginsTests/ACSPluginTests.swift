import ACSResponses
import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite("ACS plugin")
struct ACSPluginTests {
  @Test func metricsLatest() async throws {
    let request = HSRACSRequest(region: "us-west-2", id: "i-abc", name: "resident_bytes")
    let action = try #require(try ACSPlugin.validate("metrics.latest", request))
    let response = try await action.perform(request) { method, path, query, body in
      #expect(method == "GET" && path == "v1/metrics/instance/i-abc")
      #expect(query.isEmpty && body == nil)
      return Data("""
        {"id":"instance/i-abc","series":{"resident_bytes":[{"at":"2026-01-02T00:00:00Z","value":12},
          {"at":"2026-01-01T00:00:00Z","value":8}]}}
        """.utf8)
    }
    #expect(try HSRWire.decode(HSRACSMetricSample.self, from: response).value == 12)
    for invalid in [HSRACSRequest(id: "h-../x", name: "disk"), HSRACSRequest(id: "h-a", project: "other", name: "disk")] {
      #expect(throws: CloudCommandError.self) { try ACSPlugin.validate("metrics.latest", invalid) }
    }
    await #expect(throws: CloudCommandError.self) {
      try await action.perform(request) { _, _, _, _ in Data(#"{"id":"instance/i-abc","series":{}}"#.utf8) }
    }
  }

  @Test func cairnCreationKeepsTheOwnershipWarningAndRefusesExtraFields() async throws {
    let request = HSRACSRequest(id: "o-acme", name: "maps")
    let action = try #require(try ACSPlugin.validate("repositories.create", request))
    for owned in [false, true] {
      let response = try await action.perform(request) { method, path, query, data in
        #expect(method == "POST" && path == "v1/cairn/repositories" && query.isEmpty)
        let body = try JSONDecoder().decode([String: String].self, from: #require(data))
        #expect(body == ["organization": "o-acme", "name": "maps"])
        let warning = owned ? "null" : #""Retry ownership""#
        return Data("""
          {"repository":{"name":"maps","organization":"o-acme","arn":"arn:acs:cairn::o-acme:repo/maps"},
          "owned":\(owned),"warning":\(warning)}
          """.utf8)
      }
      let result = try HSRWire.decode(HSRACSCairnCreation.self, from: response)
      #expect(result.owned == owned)
      #expect(result.warning == (owned ? nil : "Retry ownership"))
    }
    await #expect(throws: CloudCommandError.self) {
      try await action.perform(request) { _, _, _, _ in
        Data(#"{"repository":{"name":"maps","organization":"o-acme","arn":"arn:acs:cairn::o-other:repo/maps"},"owned":true}"#.utf8)
      }
    }
    let extra = HSRACSRequest(id: "o-acme", project: "other", name: "maps")
    await #expect(throws: CloudCommandError.self) {
      try await action.perform(extra) { _, _, _, _ in
        Issue.record("unexpected request")
        return Data()
      }
    }
  }

  @Test func cairnDeletionSelectsOneRepositoryAndPropagatesRefusals() async throws {
    let request = HSRACSRequest(id: "o-acme", name: "maps")
    let action = try #require(try ACSPlugin.validate("repositories.delete", request))
    let response = try await action.perform(request) { method, path, query, data in
      #expect(method == "DELETE" && path == "v1/cairn/repositories/o-acme/maps")
      #expect(query.isEmpty && data == nil)
      return Data()
    }
    #expect(try HSRWire.decode(HSRACSDeleted.self, from: response).id == "maps")
    struct ActiveChangesets: Error {}
    await #expect(throws: ActiveChangesets.self) {
      try await action.perform(request) { _, _, _, _ in throw ActiveChangesets() }
    }
    for invalid in [HSRACSRequest(id: "..", name: "maps"), HSRACSRequest(id: "o-acme", name: "maps/private"),
                    HSRACSRequest(id: "o-acme", project: "other", name: "maps")] {
      await #expect(throws: CloudCommandError.self) {
        try await action.perform(invalid) { _, _, _, _ in
          Issue.record("unexpected deletion")
          return Data()
        }
      }
    }
  }

  @Test func instanceStatusIsReadOnlyAndScoped() async throws {
    let request = HSRACSRequest(region: "ap-northeast-2", id: "i-abc")
    let action = try #require(try ACSPlugin.validate("instances.status", request))
    for invalid in [HSRACSRequest(id: "../bad"), HSRACSRequest(id: "i-abc", project: "other")] {
      #expect(throws: (any Error).self) { try ACSPlugin.validate("instances.status", invalid) }
    }
    let response = try await action.perform(request) { method, path, query, body in
      #expect(method == "GET" && path == "v1/compute/instances/i-abc/status")
      #expect(query.isEmpty && body == nil)
      return Data("""
        {"instanceId":"i-abc","instanceState":"running","observedState":"running","observedAt":100,
         "systemStatus":{"status":"ok"},"instanceStatus":{"status":"ok"},"reachability":"passed",
         "outbound":{"status":"exhausted","remainingBytes":"0","measuredAt":99,"resetsAt":86400}}
        """.utf8)
    }
    let result = try HSRWire.decode(HSRACSInstanceStatus.self, from: response)
    #expect(result.reachability == "passed")
    #expect(result.outbound.status == .exhausted)
    #expect(result.outbound.resetsAt == 86_400)
  }

  @Test func instanceOutboundQuotaPreservesExactBytesAndRequiresAnExplicitChange() async throws {
    let read = HSRACSRequest(region: "us-west-2", id: "i-abc", project: "proj-a")
    let write = HSRACSRequest(region: read.region, id: read.id, project: read.project,
                              outboundChange: .init(bytesPerDay: 500_000_000, fromUTC: "2026-12-30"))
    #expect(throws: (any Error).self) { try ACSPlugin.validate("quota.setOutbound", read) }
    #expect(throws: (any Error).self) { try ACSPlugin.validate("quota.outbound", write) }
    let body = Data(#"{"project":"proj-a","instance":"i-abc","bytesPerDay":500000000,"fromUTC":"2026-12-30"}"#.utf8)
    let response = try await ACSPlugin.outboundQuota("quota.setOutbound", request: write) { method, path, query, data in
      #expect(method == "PUT" && path == "v1/iam/quotas/proj-a/outbound/i-abc" && query.isEmpty)
      let payload = try #require(data)
      #expect(String(decoding: payload, as: UTF8.self) == #"{"bytesPerDay":500000000,"fromUTC":"2026-12-30"}"#)
      return body
    }
    #expect(try HSRWire.decode(HSRACSOutboundQuota.self, from: response).bytesPerDay == 500_000_000)
    let current = try await ACSPlugin.outboundQuota("quota.outbound", request: read) { method, path, query, data in
      #expect(method == "GET" && path == "v1/iam/quotas/proj-a/outbound/i-abc" && query.isEmpty && data == nil)
      return body
    }
    #expect(try HSRWire.decode(HSRACSOutboundQuota.self, from: current).instance == "i-abc")
  }

  @Test func aCheckpointTakesOnlyTheTransferAndRegion() throws {
    let transfer = UUID().uuidString
    let query = HSRACSRequest(region: "eu-west-3")
    let input = HSRACSRequest(region: "eu-west-3", id: transfer)
    #expect(try ACSPlugin.validate("fleet.transfer", query) == nil)
    #expect(try ACSPlugin.validate("fleet.checkpoint", input) == nil)
    #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.transfer", input) }
    for bad in [query, HSRACSRequest(id: "../bad"), HSRACSRequest(id: transfer, project: "other")] {
      #expect(throws: (any Error).self) { try ACSPlugin.validate("fleet.checkpoint", bad) }
    }
  }

  @Test func stackPlanKeepsTypedResourcesAndRejectsUnnamedProjects() throws {
    let definition = HSRACSStackDefinition(queues: [HSRACSStackQueue("orders")], topics: ["receipts"])
    var input = HSRACSRequest(project: "shop", name: "messaging")
    input.stackDefinition = definition
    let answer = try ACSPlugin.handle("stacks.plan", payload: HSRWire.encode(input)) { operation, request in
      #expect(operation == "stacks.plan")
      return try HSRWire.encode(request.stackDefinition)
    }
    #expect(try HSRWire.decode(HSRACSStackDefinition.self, from: answer) == definition)
    input.project = nil
    #expect(throws: (any Error).self) { try ACSPlugin.validate("stacks.plan", input) }
  }

  private static func body(_ fixture: String) throws -> Data {
    Data(try CloudPluginFixtures.text("acs-call-\(fixture).txt").utf8)
  }

  @Test(arguments: ["call", "raw", "GET", "instances.list/../secrets"])
  func refusesUnrecognizedActionsBeforeTheHost(_ operation: String) throws {
    let payload = try HSRWire.encode(HSRACSRequest(path: "v1/iam/whoami"))
    #expect(throws: CloudCommandError.unsupported(app: "ACS", operation: operation)) {
      try ACSPlugin.handle(operation, payload: payload) { _, _ in
        Issue.record("Unknown operation reached the host")
        return Data()
      }
    }
  }

  @Test func listsInstancesInTheRequestedRegionAndState() async throws {
    let request = HSRACSRequest(region: "us-west-2", state: "running")
    let payload = try ACSPlugin.handle("instances.list", payload: HSRWire.encode(request)) { operation, input in
      #expect(operation == "instances.list" && input == request)
      return try HSRWire.encode(input)
    }
    let input = try HSRWire.decode(HSRACSRequest.self, from: payload)
    let action = try #require(try ACSPlugin.validate("instances.list", input))
    let data = try await action.perform(input) { method, path, _, _ in
      #expect(method == "GET" && path == "v1/compute/instances")
      return try Self.body("instances")
    }
    let instances = try HSRWire.decode([HSRACSInstance].self, from: data)
    #expect(instances.map(\.id) == ["i-9f2c"])
    #expect(instances.first?.size == HSRACSCapacity(cpus: 2, memoryMib: 2048, storageGib: 20))
    #expect(instances.first?.tags == ["team": "web"])
    let catalog = try await ACSResourceAction.regions.perform(HSRACSRequest()) { method, path, _, _ in
      #expect(method == "GET" && path == "v1/system/regions")
      return try Self.body("regions")
    }
    #expect(try HSRWire.decode([HSRACSRegion].self, from: catalog).contains { $0.name == request.region })
  }

  @Test func aSecretVersionTravelsOnlyInTheBody() async throws {
    let value = UUID().uuidString
    let request = HSRACSRequest(project: "prj_web", name: "db-pw", value: value)
    let data = try await ACSResourceAction.secretsPut.perform(request) { method, path, _, body in
      if method == "GET" { return try Self.body("secrets") }
      #expect(method == "POST" && path == "v1/secrets/sec_41/versions")
      let bytes = try #require(body)
      #expect(try JSONDecoder().decode([String: String].self, from: bytes)["value"] == value)
      return Data(#"{"id":"sec_41","name":"db-pw","versions":[{"version":1},{"version":2}]}"#.utf8)
    }
    #expect(try HSRWire.decode(HSRACSSecret.self, from: data).versions?.count == 2)
  }

  @Test func invokeWaitsForTheResultAndSendsThePayload() async throws {
    let request = HSRACSRequest(id: "fn_resize", version: "3", payload: #"{"w":64}"#, waitSeconds: 10)
    let data = try await ACSResourceAction.functionsInvoke.perform(request) { method, path, query, body in
      #expect(method == "POST" && body == request.payload.map { Data($0.utf8) })
      #expect(path == "v1/workers/functions/fn_resize/invoke")
      #expect(query == ["sync": "true", "wait": "10", "version": "3"])
      return try Self.body("invocation")
    }
    let invocation = try HSRWire.decode(HSRACSInvocation.self, from: data)
    #expect(invocation.state == "completed")
    #expect(invocation.result == #"{"ok":true}"#)
  }

  @Test func queuePageKeepsItsContinuationAtScale() async throws {
    let input = HSRACSRequest(limit: 1, offset: 1_000_000)
    let action = try #require(try ACSPlugin.validate("queues.list", input))
    let elapsed = try await ContinuousClock().measure {
      for _ in 0..<1000 {
        let response = try await action.perform(input) { method, path, query, body in
          #expect(method == "GET" && path == "v1/queues" && body == nil)
          #expect(query == ["limit": "1", "offset": "1000000"])
          return Data("""
            {"items":[{"id":"q1","name":"orders","project":"p1","region":"west","visibilityTimeout":60,
            "maxReceive":3,"createdAt":"2026-01-01T04:30:01Z"}],"nextOffset":1000001}
            """.utf8)
        }
        let page = try HSRWire.decode(HSRACSQueuePage.self, from: response)
        #expect(page.items.first?.name == "orders" && page.nextOffset == 1_000_001)
      }
    }
    print("Read 1000 individual queue pages through HSR in \(elapsed)")
  }

  @Test func refusesUntrustedRegionsAndEscapingPathsBeforeCallingTheHost() throws {
    for input in [
      HSRACSRequest(region: "https://untrusted.example", vault: "v", path: "a", localPath: "local"),
      HSRACSRequest(vault: "v", path: "a", localPath: "../private"),
    ] {
      let payload = try HSRWire.encode(input)
      #expect(throws: CloudCommandError.self) {
        try ACSPlugin.handle("files.upload", payload: payload) { _, _ in
          Issue.record("Invalid transfer reached the host")
          return Data()
        }
      }
    }
  }

  @Test func placementPinsStayTogetherOnTheHost() throws {
    let request = HSRACSRequest(region: "eu-west-3", id: "machine", volume: "disk", address: "::1")
    let result = try ACSPlugin.handle("fleet.reconcile", payload: HSRWire.encode(request)) { operation, input in
      #expect(operation == "fleet.reconcile" && input == request)
      return try HSRWire.encode(false)
    }
    #expect(try !HSRWire.decode(Bool.self, from: result))
  }

  @Test(arguments: ["worker", "workerAndAgent", "controller", "both"])
  func bootAssemblyKeepsEverySourceAndTheSelectedRegion(role: String) throws {
    let controller = role == "controller" || role == "both"
    let sources = HSRACSBootSources(
      base: "r-0123456789abcdef", controlPlane: controller ? "r-1111111111111111" : nil,
      account: controller ? "r-2222222222222222" : nil, instance: "r-3333333333333333",
      worker: role == "both" || role == "workerAndAgent" ? "r-5555555555555555" : nil)
    let request = HSRACSRequest(region: "eu-west-3", bootSources: sources)
    let response = try ACSPlugin.handle("fleet.releases.compose", payload: HSRWire.encode(request)) { operation, input in
      #expect(input == request)
      #expect(try ACSPlugin.validate(operation, input) == nil)
      return try HSRWire.encode("r-4444444444444444")
    }
    #expect(try HSRWire.decode(String.self, from: response) == "r-4444444444444444")
  }

  @Test func bootAssemblyRejectsMalformedSourcesAndUnrelatedFieldsBeforeTheHost() throws {
    let valid = "r-0123456789abcdef"
    let sources = HSRACSBootSources(base: valid, controlPlane: valid, account: valid, instance: valid)
    let requests: [HSRACSRequest] = [
      .init(),
      .init(bootSources: .init(base: valid, controlPlane: valid, instance: valid)),
      .init(bootSources: .init(base: valid, account: valid, instance: valid)),
      .init(bootSources: .init(base: valid, instance: valid, worker: "../worker")),
      .init(bootSources: .init(base: "", controlPlane: valid, account: valid, instance: valid)),
      .init(bootSources: .init(base: valid, controlPlane: "r-0123456789abcdeF", account: valid, instance: valid)),
      .init(bootSources: .init(base: valid, controlPlane: valid, account: "../account", instance: valid)),
      .init(bootSources: .init(base: valid, controlPlane: valid, account: valid, instance: valid + "0")),
      .init(bootSources: .init(base: valid, controlPlane: valid, account: valid, instance: valid, worker: "../worker")),
      .init(region: "https://example.invalid", bootSources: sources),
      .init(path: "v1/fleet/rollouts", bootSources: sources),
      .init(machines: ["controller"], bootSources: sources),
    ]
    for request in requests {
      let payload = try HSRWire.encode(request)
      #expect(throws: CloudCommandError.self) {
        try ACSPlugin.handle("fleet.releases.compose", payload: payload) { _, _ in
          Issue.record("Invalid assembly reached the host")
          return Data()
        }
      }
    }
  }

  @Test func passesCursorAndPropagatesHostRefusals() throws {
    let request = HSRACSRequest(limit: 4, stream: "instances/app", after: 26)
    let payload = try HSRWire.encode(request)
    let error = CloudCommandError.unknownRegion("unknown", known: ["east"])
    #expect(throws: error) {
      try ACSPlugin.handle("logs.page", payload: payload) { operation, input in
        #expect(operation == "logs.page" && input == request)
        throw error
      }
    }
  }
}
