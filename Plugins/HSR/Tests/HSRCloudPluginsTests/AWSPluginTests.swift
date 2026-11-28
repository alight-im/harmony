import Foundation
@testable import HSRCloudPlugins
import HarmonyHSR
import Testing

@Suite("AWS plugin")
struct AWSPluginTests {
  @Test func readsPascalCaseKeysAsCamelCase() {
    #expect(AWSKeys.camelCase("InstanceId") == "instanceId")
    #expect(AWSKeys.camelCase("TTL") == "ttl")
    #expect(AWSKeys.camelCase("DNSName") == "dnsName")
    #expect(AWSKeys.camelCase("ETag") == "eTag")
    #expect(AWSKeys.camelCase("Ipv6CidrBlock") == "ipv6CidrBlock")
    #expect(AWSKeys.camelCase("logGroupName") == "logGroupName")
  }

  @Test func describesInstancesAsFlatRecords() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ec2-describe-instances.json") }
    let data = try AWSPlugin.handle(
      "ec2.instances",
      payload: try CloudPluginFixtures.payload(HSRAWSRequest(region: "us-east-1", profile: "ops", states: ["running"])),
      run: host.run)
    let instance = try #require(try JSONDecoder().decode([HSRAWSInstance].self, from: data).first)
    #expect(instance.id == "i-0123456789abcdef0")
    #expect(instance.name == "tcs.us-east-1.control-plane")
    #expect(instance.state == "running")
    #expect(instance.availabilityZone == "us-east-1a")
    #expect(instance.ipv6Addresses == ["2600:1f18:abc:de00::12"])
    #expect(instance.securityGroupIds == ["sg-0f00ba5"])
    #expect(instance.tags["role"] == "control-plane")
    let arguments = try #require(host.commands.first?.arguments)
    #expect(Array(arguments.prefix(4)) == ["ec2", "describe-instances", "--max-items", "200"])
    #expect(arguments.contains(#"[{"Name":"instance-state-name","Values":["running"]}]"#))
    #expect(Array(arguments.suffix(4)) == ["--region", "us-east-1", "--profile", "ops"])
    #expect(arguments.contains("--no-cli-pager"))
    #expect(host.commands.first?.environment["AWS_PAGER"] == "")
  }

  @Test func readsSecurityGroupRules() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ec2-describe-security-groups.json") }
    let data = try AWSPlugin.handle(
      "ec2.securityGroups", payload: try CloudPluginFixtures.payload(HSRAWSRequest(vpcId: "vpc-0123abcd")), run: host.run)
    let group = try #require(try JSONDecoder().decode([HSRAWSSecurityGroup].self, from: data).first)
    #expect(group.inbound == [
      HSRAWSPermission(ipProtocol: "tcp", fromPort: 8090, toPort: 8090, cidrs: [], ipv6Cidrs: ["2001:db8::/32"], groupIds: ["sg-0worker"])
    ])
    #expect(group.outbound.first?.cidrs == ["0.0.0.0/0"])
  }

  @Test func sumsGroupedCostsInUSEast1() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ce-get-cost-and-usage.json") }
    let data = try AWSPlugin.handle(
      "ce.summary",
      payload: try CloudPluginFixtures.payload(HSRAWSRequest(region: "eu-west-1", start: "2026-11-01", end: "2026-11-28")),
      run: host.run)
    let period = try #require(try JSONDecoder().decode([HSRAWSCostPeriod].self, from: data).first)
    #expect(abs(period.total - 42.7034567) < 0.000001)
    #expect(period.unit == "USD")
    #expect(period.groups.count == 2)
    #expect(period.estimated)
    let arguments = try #require(host.commands.first?.arguments)
    #expect(arguments.contains("Start=2026-11-01,End=2026-11-28"))
    #expect(Array(arguments.suffix(2)) == ["--region", "us-east-1"])
  }

  @Test func leavesSecureStringValuesOut() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ssm-get-parameters-by-path.json") }
    let data = try AWSPlugin.handle(
      "ssm.parameters", payload: try CloudPluginFixtures.payload(HSRAWSRequest(path: "/tcs")), run: host.run)
    let parameters = try JSONDecoder().decode([HSRAWSParameter].self, from: data)
    #expect(parameters.map(\.value) == ["us-east-1", nil])
    #expect(host.commands.first?.arguments.contains("--no-with-decryption") == true)
  }

  @Test func putParameterSendsTheValueOnStandardInput() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: #"{"Version": 6, "Tier": "Standard"}"#) }
    let data = try AWSPlugin.handle(
      "ssm.put", payload: try CloudPluginFixtures.payload(HSRAWSRequest(name: "/tcs/token", value: "tok-123", overwrite: true)),
      run: host.run)
    #expect(try JSONDecoder().decode(HSRAWSParameterVersion.self, from: data) == HSRAWSParameterVersion(version: 6, tier: "Standard"))
    let command = try #require(host.commands.first)
    #expect(!command.arguments.joined().contains("tok-123"))
    let input = try JSONSerialization.jsonObject(with: try #require(command.input)) as? [String: Any]
    #expect(input?["Value"] as? String == "tok-123")
    #expect(input?["Type"] as? String == "SecureString")
  }

  @Test func splitsALambdaPayloadFromItsMetadata() throws {
    let invocation = try AWSPlugin.lambdaInvocation(try CloudPluginFixtures.text("aws-lambda-invoke.txt"))
    #expect(invocation.statusCode == 200)
    #expect(invocation.executedVersion == "$LATEST")
    #expect(invocation.functionError == nil)
    #expect(invocation.payload == #"{"statusCode": 200, "body": "resized"}"#)
  }

  @Test func hostedZoneIdsLoseTheirPrefixAndUpsertsGoOnInput() throws {
    let host = RecordingHost { command in
      command.arguments[1] == "list-hosted-zones"
        ? try CloudPluginFixtures.output("aws-route53-list-hosted-zones.json")
        : HSRCommandResult(exitCode: 0, output: #"{"ChangeInfo": {"Id": "/change/C2682N5HXP0BZ4", "Status": "PENDING", "SubmittedAt": "2026-11-28T10:00:00Z"}}"#)
    }
    let zones = try JSONDecoder().decode(
      [HSRAWSHostedZone].self,
      from: try AWSPlugin.handle("route53.zones", payload: try CloudPluginFixtures.payload(HSRAWSRequest()), run: host.run))
    #expect(zones == [HSRAWSHostedZone(id: "Z0123456789ABCDEFGHIJ", name: "example.com.", isPrivate: false, recordCount: 12)])
    let change = try JSONDecoder().decode(
      HSRAWSChange.self,
      from: try AWSPlugin.handle(
        "route53.upsert",
        payload: try CloudPluginFixtures.payload(
          HSRAWSRequest(name: "api.example.com.", zoneId: "Z0123456789ABCDEFGHIJ", recordType: "AAAA", values: ["2001:db8::1"], ttl: 60)),
        run: host.run))
    #expect(change.id == "C2682N5HXP0BZ4")
    let batch = String(decoding: try #require(host.commands.last?.input), as: UTF8.self)
    #expect(batch.contains("UPSERT"))
    #expect(batch.contains("2001:db8::1"))
  }

  @Test func logEventsStartSinceMinutesBeforeNow() throws {
    let host = RecordingHost { _ in
      HSRCommandResult(exitCode: 0, output: #"{"events": [{"logStreamName": "2026/11/28/[$LATEST]ab", "timestamp": 1764324000000, "message": "ERROR boom\n", "eventId": "1"}]}"#)
    }
    let data = try AWSPlugin.handle(
      "logs.events",
      payload: try CloudPluginFixtures.payload(HSRAWSRequest(group: "/aws/lambda/api", filter: "ERROR", sinceMinutes: 10)),
      now: Date(timeIntervalSince1970: 1_764_324_600), run: host.run)
    let events = try JSONDecoder().decode([HSRAWSLogEvent].self, from: data)
    #expect(events.first?.message == "ERROR boom\n")
    let arguments = try #require(host.commands.first?.arguments)
    let start = try #require(arguments.firstIndex(of: "--start-time"))
    #expect(arguments[start + 1] == "1764324000000")
  }

  @Test func refusesOptionLikeValuesAndPathsOutsideTheWorkFolder() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "{}") }
    #expect(throws: CloudCommandError.self) {
      try AWSPlugin.handle(
        "s3.copy", payload: try CloudPluginFixtures.payload(HSRAWSRequest(source: "/etc/passwd", destination: "s3://b/k")),
        run: host.run)
    }
    #expect(throws: CloudCommandError.self) {
      try AWSPlugin.handle("ec2.terminate", payload: try CloudPluginFixtures.payload(HSRAWSRequest(ids: ["--dry-run"])), run: host.run)
    }
    #expect(throws: CloudCommandError.self) {
      try AWSPlugin.handle("ec2.terminate", payload: try CloudPluginFixtures.payload(HSRAWSRequest()), run: host.run)
    }
    #expect(host.commands.isEmpty)
  }

  @Test func aFailedCallCarriesTheCLIsMessage() throws {
    let host = RecordingHost { _ in
      HSRCommandResult(exitCode: 255, output: "\nError when retrieving token from sso: Token has expired and refresh failed\n")
    }
    do {
      _ = try AWSPlugin.handle("identity", payload: try CloudPluginFixtures.payload(HSRAWSRequest()), run: host.run)
      Issue.record("identity should have failed")
    } catch let error as CloudCommandError {
      #expect(error.errorDescription?.contains("Token has expired") == true)
      #expect(error.errorDescription?.contains("aws sts get-caller-identity") == true)
    }
  }
}
