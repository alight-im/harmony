import Foundation
import HarmonyHSR
import Testing
@testable import HSRCloudPlugins

@Suite("AWS plugin")
struct AWSPluginTests {
  private func call(_ request: HSRAWSCallRequest, host: RecordingHost) throws -> HSRAWSCallAnswer {
    try JSONDecoder().decode(
      HSRAWSCallAnswer.self, from: try AWSPlugin.handle("call", payload: try CloudPluginFixtures.payload(request), run: host.run))
  }

  @Test func runsTheOperationWithItsInputOnStandardInput() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ec2-describe-instances.json") }
    let input = #"{"Filters":[{"Name":"instance-state-name","Values":["running"]}]}"#
    let answer = try call(
      HSRAWSCallRequest(service: "ec2", operation: "describe-instances", input: input, region: "us-east-1", profile: "ops"),
      host: host)
    #expect(answer.error == nil)
    #expect(answer.output?.contains("i-0123456789abcdef0") == true)
    let command = try #require(host.commands.first)
    #expect(Array(command.arguments.prefix(4)) == ["ec2", "describe-instances", "--cli-input-json", "file:///dev/stdin"])
    #expect(Array(command.arguments.suffix(4)) == ["--region", "us-east-1", "--profile", "ops"])
    #expect(command.input == Data(input.utf8))
    #expect(!command.arguments.joined().contains("running"))
    #expect(command.environment["AWS_PAGER"] == "")
  }

  @Test func refusesADestructiveOperationWithoutConfirmation() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "{}") }
    let refused = try call(HSRAWSCallRequest(service: "ec2", operation: "terminate-instances", input: "{}"), host: host)
    #expect(refused.error?.kind == .confirmationRequired)
    #expect(host.commands.isEmpty)
    let confirmed = try call(
      HSRAWSCallRequest(service: "ec2", operation: "terminate-instances", input: "{}", confirmed: true), host: host)
    #expect(confirmed.error == nil)
    #expect(host.commands.count == 1)
  }

  @Test func streamsFilesAndRunsWaiters() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "") }
    _ = try call(
      HSRAWSCallRequest(service: "s3api", operation: "get-object", input: #"{"Bucket":"b","Key":"k"}"#, download: "out/k.txt"),
      host: host)
    #expect(host.commands.last?.arguments.prefix(5).last == "out/k.txt")
    _ = try call(
      HSRAWSCallRequest(
        service: "s3api", operation: "put-object", input: #"{"Bucket":"b","Key":"k"}"#,
        upload: AWSUpload(argument: "--body", file: "in/k.txt")),
      host: host)
    #expect(host.commands.last?.arguments.contains("--body") == true)
    _ = try call(
      HSRAWSCallRequest(service: "ec2", operation: "instance-running", input: "{}", waiter: true, timeoutSeconds: 660), host: host)
    #expect(Array(host.commands.last?.arguments.prefix(3) ?? []) == ["ec2", "wait", "instance-running"])
    #expect(host.commands.last?.timeoutSeconds == 660)
  }

  @Test func readsAWSErrorCodesAndCredentialFailures() throws {
    let host = RecordingHost { command in
      command.arguments[0] == "ec2"
        ? HSRCommandResult(
          exitCode: 254,
          output: "\nAn error occurred (InvalidInstanceID.NotFound) when calling the DescribeInstances operation: The instance ID 'i-1' does not exist\n")
        : HSRCommandResult(exitCode: 255, output: "\nError when retrieving token from sso: Token has expired and refresh failed\n")
    }
    let missing = try call(HSRAWSCallRequest(service: "ec2", operation: "describe-instances", input: "{}"), host: host)
    #expect(missing.error?.kind == .service)
    #expect(missing.error?.code == "InvalidInstanceID.NotFound")
    #expect(missing.error?.message == "The instance ID 'i-1' does not exist")
    let expired = try call(HSRAWSCallRequest(service: "sts", operation: "get-caller-identity", input: "{}"), host: host)
    #expect(expired.error?.kind == .credentials)
  }

  @Test func refusesNamesThatAreNotCLINamesAndPathsOutsideTheWorkFolder() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "{}") }
    #expect(throws: CloudCommandError.self) {
      try call(HSRAWSCallRequest(service: "ec2", operation: "--debug", input: "{}"), host: host)
    }
    #expect(throws: CloudCommandError.self) {
      try call(HSRAWSCallRequest(service: "s3api", operation: "get-object", input: "{}", download: "/etc/passwd"), host: host)
    }
    #expect(host.commands.isEmpty)
  }

  @Test func copiesWithTheHighLevelS3CommandsAndRemovesOnlyWhenConfirmed() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "") }
    _ = try AWSPlugin.handle(
      "s3.copy", payload: try CloudPluginFixtures.payload(HSRAWSTransferRequest(source: "build/app.zip", destination: "s3://b/app.zip")),
      run: host.run)
    #expect(Array(host.commands.last?.arguments.prefix(4) ?? []) == ["s3", "cp", "build/app.zip", "s3://b/app.zip"])
    let refused = try JSONDecoder().decode(
      HSRAWSCallAnswer.self,
      from: try AWSPlugin.handle(
        "s3.remove", payload: try CloudPluginFixtures.payload(HSRAWSTransferRequest(source: "s3://b/logs/", recursive: true)),
        run: host.run))
    #expect(refused.error?.kind == .confirmationRequired)
    #expect(host.commands.count == 1)
  }
}
