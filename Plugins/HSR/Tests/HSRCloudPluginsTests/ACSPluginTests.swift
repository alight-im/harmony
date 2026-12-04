import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite("ACS plugin")
struct ACSPluginTests {
  private func body(_ fixture: String) throws -> Data {
    Data(try CloudPluginFixtures.text("acs-call-\(fixture).txt").utf8)
  }

  @Test func listsInstancesInTheRequestedRegionAndState() throws {
    let request = HSRACSRequest(region: "us-west-2", state: "running")
    let data = try ACSPlugin.handle("instances.list", payload: try JSONEncoder().encode(request)) { operation, input in
      #expect(operation == "raw")
      #expect(input.method == "GET" && input.path == "v1/compute/instances")
      #expect(input.region == request.region)
      return try body("instances")
    }
    let instances = try JSONDecoder().decode([HSRACSInstance].self, from: data)
    #expect(instances.map(\.id) == ["i-9f2c"])
    #expect(instances.first?.size == HSRACSCapacity(cpus: 2, memoryMib: 2048, storageGib: 20))
    #expect(instances.first?.tags == ["team": "web"])
    let catalog = try ACSPlugin.handle("regions", payload: try JSONEncoder().encode(HSRACSRequest())) { _, input in
      #expect(input.region == nil)
      return try body("regions")
    }
    #expect(try JSONDecoder().decode([HSRACSRegion].self, from: catalog).contains { $0.name == request.region })
  }

  @Test func aSecretVersionTravelsOnlyInTheBody() throws {
    let value = UUID().uuidString
    let request = HSRACSRequest(project: "prj_web", name: "db-pw", value: value)
    let data = try ACSPlugin.handle("secrets.put", payload: try JSONEncoder().encode(request)) { _, input in
      if input.method == "GET" { return try body("secrets") }
      #expect(input.method == "POST" && input.path == "v1/secrets/sec_41/versions")
      let bytes = Data(try #require(input.body).utf8)
      #expect(try JSONDecoder().decode([String: String].self, from: bytes)["value"] == value)
      return Data(#"{"id":"sec_41","name":"db-pw","versions":[{"version":1},{"version":2}]}"#.utf8)
    }
    #expect(try JSONDecoder().decode(HSRACSSecret.self, from: data).versions?.count == 2)
  }

  @Test func invokeWaitsForTheResultAndSendsThePayload() throws {
    let request = HSRACSRequest(id: "fn_resize", version: "3", payload: #"{"w":64}"#, waitSeconds: 10)
    let data = try ACSPlugin.handle("functions.invoke", payload: try JSONEncoder().encode(request)) { _, input in
      #expect(input.method == "POST" && input.body == request.payload)
      #expect(input.path == "v1/workers/functions/fn_resize/invoke?sync=true&wait=10&version=3")
      return try body("invocation")
    }
    let invocation = try JSONDecoder().decode(HSRACSInvocation.self, from: data)
    #expect(invocation.state == "completed")
    #expect(invocation.result == #"{"ok":true}"#)
  }

  @Test func refusesUntrustedRegionsAndEscapingPathsBeforeCallingTheHost() throws {
    for input in [
      HSRACSRequest(region: "https://untrusted.example", vault: "v", path: "a", localPath: "local"),
      HSRACSRequest(vault: "v", path: "a", localPath: "../private"),
    ] {
      let payload = try JSONEncoder().encode(input)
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
    let result = try ACSPlugin.handle("fleet.reconcile", payload: JSONEncoder().encode(request)) { operation, input in
      #expect(operation == "fleet.reconcile" && input == request)
      return try JSONEncoder().encode(false)
    }
    #expect(try !JSONDecoder().decode(Bool.self, from: result))
  }

  @Test func passesCursorAndPropagatesHostRefusals() throws {
    let request = HSRACSRequest(limit: 4, stream: "instances/app", after: 26)
    let payload = try JSONEncoder().encode(request)
    let error = CloudCommandError.unknownRegion("unknown", known: ["east"])
    #expect(throws: error) {
      try ACSPlugin.handle("logs.page", payload: payload) { operation, input in
        #expect(operation == "logs.page" && input == request)
        throw error
      }
    }
  }
}
