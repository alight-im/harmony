import Foundation
import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite("ACS plugin")
struct ACSPluginTests {
  @Test func listsInstancesFilteredByState() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("acs-call-instances.txt") }
    let data = try ACSPlugin.handle(
      "instances.list", payload: try CloudPluginFixtures.payload(HSRACSRequest(state: "running")), run: host.run)
    let instances = try JSONDecoder().decode([HSRACSInstance].self, from: data)
    #expect(instances.map(\.id) == ["i-9f2c"])
    #expect(instances.first?.size == HSRACSCapacity(cpus: 2, memoryMib: 2048, storageGib: 20))
    #expect(instances.first?.tags == ["team": "web"])
    #expect(host.commands.map(\.arguments) == [["call", "GET", "v1/compute/instances"]])
    #expect(host.commands.first?.environment == [:])
  }

  @Test func aRegionNameRunsAgainstThatRegionsControlPlane() throws {
    let host = RecordingHost { command in
      command.arguments == ["call", "GET", "v1/system/regions"]
        ? try CloudPluginFixtures.output("acs-call-regions.txt")
        : try CloudPluginFixtures.output("acs-call-instances.txt")
    }
    _ = try ACSPlugin.handle(
      "instances.list", payload: try CloudPluginFixtures.payload(HSRACSRequest(region: "us-west-2")), run: host.run)
    #expect(host.commands.count == 2)
    #expect(host.commands.first?.environment == [:])
    #expect(host.commands.last?.environment == ["ACS_ADDRESS": "https://[fd7a:115c:a1e0::2]:8090"])
  }

  @Test func anUnknownRegionNamesTheKnownOnes() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("acs-call-regions.txt") }
    #expect(throws: CloudCommandError.unknownRegion("eu-west-9", known: ["us-east-1", "us-west-2"])) {
      try ACSPlugin.handle(
        "regions", payload: try CloudPluginFixtures.payload(HSRACSRequest(region: "eu-west-9")), run: host.run)
    }
  }

  @Test func putSecretAddsAVersionWithTheValueOnStandardInput() throws {
    let host = RecordingHost { command in
      command.arguments.contains("-")
        ? HSRCommandResult(exitCode: 0, output: "status 201\n{\"id\":\"sec_41\",\"name\":\"db-pw\",\"versions\":[{\"version\":1},{\"version\":2}]}\n")
        : try CloudPluginFixtures.output("acs-call-secrets.txt")
    }
    let data = try ACSPlugin.handle(
      "secrets.put",
      payload: try CloudPluginFixtures.payload(HSRACSRequest(project: "prj_web", name: "db-pw", value: "hunter2")),
      run: host.run)
    let secret = try JSONDecoder().decode(HSRACSSecret.self, from: data)
    #expect(secret.versions?.count == 2)
    let write = try #require(host.commands.last)
    #expect(write.arguments == ["call", "POST", "v1/secrets/sec_41/versions", "-"])
    #expect(!write.arguments.joined().contains("hunter2"))
    #expect(String(decoding: try #require(write.input), as: UTF8.self) == #"{"value":"hunter2"}"#)
  }

  @Test func invokeWaitsForTheResultAndSendsThePayloadOnInput() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("acs-call-invocation.txt") }
    let data = try ACSPlugin.handle(
      "functions.invoke",
      payload: try CloudPluginFixtures.payload(HSRACSRequest(id: "fn_resize", version: "3", payload: #"{"w":64}"#, waitSeconds: 10)),
      run: host.run)
    let invocation = try JSONDecoder().decode(HSRACSInvocation.self, from: data)
    #expect(invocation.state == "completed")
    #expect(invocation.result == #"{"ok":true}"#)
    #expect(host.commands.first?.arguments == ["call", "POST", "v1/workers/functions/fn_resize/invoke?sync=true&wait=10&version=3", "-"])
    #expect(host.commands.first?.input == Data(#"{"w":64}"#.utf8))
  }

  @Test func readsShareLinksDownloadsAndStatus() throws {
    let host = RecordingHost { command in
      switch command.arguments.first {
      case "share": HSRCommandResult(exitCode: 0, output: "https://acs.test/v1/storage/shared/abc.sig  (expires 2026-11-28 13:00:00 +0000)\n")
      case "download": HSRCommandResult(exitCode: 0, output: "wrote 1234 bytes to out/report.pdf\n")
      default: HSRCommandResult(exitCode: 1, output: "error: transport failure\n")
      }
    }
    let link = try JSONDecoder().decode(
      HSRACSShareLink.self,
      from: try ACSPlugin.handle(
        "files.share", payload: try CloudPluginFixtures.payload(HSRACSRequest(vault: "v-1", path: "pub/report.pdf", ttlSeconds: 600)),
        run: host.run))
    #expect(link == HSRACSShareLink(url: "https://acs.test/v1/storage/shared/abc.sig", expires: "2026-11-28 13:00:00 +0000"))
    #expect(host.commands.last?.arguments == ["share", "v-1", "pub/report.pdf", "--ttl", "600"])
    let download = try JSONDecoder().decode(
      HSRACSDownload.self,
      from: try ACSPlugin.handle(
        "files.download",
        payload: try CloudPluginFixtures.payload(HSRACSRequest(vault: "v-1", path: "pub/report.pdf", localPath: "out/report.pdf")),
        run: host.run))
    #expect(download == HSRACSDownload(path: "out/report.pdf", bytes: 1234))
    let status = try JSONDecoder().decode(
      HSRACSStatus.self, from: try ACSPlugin.handle("status", payload: try CloudPluginFixtures.payload(HSRACSRequest()), run: host.run))
    #expect(!status.healthy)
    #expect(status.configuration.contains("transport"))
  }

  @Test func refusesPathsOutsideTheWorkFolderAndAFailureCarriesTheCLIsWords() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 1, output: "error: 403 forbidden: compute:StopInstances\n") }
    #expect(throws: CloudCommandError.self) {
      try ACSPlugin.handle(
        "files.upload", payload: try CloudPluginFixtures.payload(HSRACSRequest(vault: "v-1", path: "a", localPath: "../secrets")),
        run: host.run)
    }
    #expect(host.commands.isEmpty)
    do {
      _ = try ACSPlugin.handle("instances.stop", payload: try CloudPluginFixtures.payload(HSRACSRequest(id: "i-9f2c")), run: host.run)
      Issue.record("stopping should have failed")
    } catch let error as CloudCommandError {
      #expect(error.errorDescription?.contains("compute:StopInstances") == true)
    }
  }
}
