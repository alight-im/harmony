import Foundation
import HarmonyHSR
import Testing
@testable import HSRCloudPlugins

@Suite("AWS plugin")
struct AWSPluginTests {
  /// A typed call as the generated functions send it: the input's members
  /// with the call's settings under `hsr.` keys.
  private func typed(_ operation: String, _ request: String, host: RecordingHost) throws -> String {
    String(decoding: try AWSPlugin.handle(operation, payload: Data(request.utf8), run: host.run), as: UTF8.self)
  }

  @Test func runsATypedOperationWithItsInputInAPrivateFileAndItsSettingsOutOfIt() throws {
    let host = RecordingHost { _ in try CloudPluginFixtures.output("aws-ec2-describe-instances.json") }
    let request = #"{"Filters":[{"Name":"instance-state-name","Values":["running"]}],"hsr.region":"us-east-1","hsr.profile":"ops","hsr.maxItems":5}"#
    let output = try typed("ec2 describe-instances", request, host: host)
    #expect(output.contains("i-0123456789abcdef0"))
    let command = try #require(host.commands.first)
    #expect(Array(command.arguments.prefix(6)) == ["ec2", "describe-instances", "--cli-input-json", "file://{hsr-input-file}", "--max-items", "5"])
    #expect(Array(command.arguments.suffix(4)) == ["--region", "us-east-1", "--profile", "ops"])
    // A file, since the CLI reads --cli-input-json twice and a pipe once.
    #expect(command.inputAsFile)
    let bytes = try #require(command.input)
    let input = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    #expect(input.keys.sorted() == ["Filters"])
    #expect(!command.arguments.joined().contains("running"))
    #expect(command.environment["AWS_PAGER"] == "")
  }

  @Test func lightsailInstancesPassesEmptyInputInAFile() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: #"{"instances":[]}"#) }
    let output = try typed("lightsail get-instances", #"{"hsr.region":"us-east-1"}"#, host: host)
    #expect(output.contains(#""instances":[]"#))
    let command = try #require(host.commands.first)
    #expect(Array(command.arguments.prefix(4)) == [
      "lightsail", "get-instances", "--cli-input-json", "file://{hsr-input-file}",
    ])
    #expect(command.inputAsFile)
    let data = try #require(command.input)
    let input = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(input.isEmpty)
  }

  @Test func refusesADestructiveOperationWithoutConfirmation() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "") }
    #expect { try typed("ec2 terminate-instances", #"{"InstanceIds":["i-1"]}"#, host: host) } throws: { error in
      (error as? AWSError)?.kind == .confirmationRequired
    }
    #expect(host.commands.isEmpty)
    let confirmed = try typed("ec2 terminate-instances", #"{"InstanceIds":["i-1"],"hsr.confirmed":true}"#, host: host)
    #expect(confirmed == "{}")
    #expect(host.commands.count == 1)
  }

  @Test func streamsFilesAndRunsWaiters() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "") }
    _ = try typed("s3api get-object", #"{"Bucket":"b","Key":"k","hsr.download":"out/k.txt"}"#, host: host)
    #expect(host.commands.last?.arguments.contains("out/k.txt") == true)
    _ = try typed("s3api put-object", #"{"Bucket":"b","Key":"k","hsr.upload":"in/k.txt","hsr.uploadArgument":"--body"}"#, host: host)
    #expect(host.commands.last?.arguments.contains("--body") == true)
    _ = try typed("ec2 wait instance-running", #"{"InstanceIds":["i-1"],"hsr.timeoutSeconds":660}"#, host: host)
    #expect(Array(host.commands.last?.arguments.prefix(3) ?? []) == ["ec2", "wait", "instance-running"])
    #expect(host.commands.last?.timeoutSeconds == 660)
  }

  @Test func throwsAWSErrorCodesAndCredentialFailures() throws {
    let host = RecordingHost { command in
      command.arguments[0] == "ec2"
        ? HSRCommandResult(
          exitCode: 254,
          output: "\nAn error occurred (InvalidInstanceID.NotFound) when calling the DescribeInstances operation: The instance ID 'i-1' does not exist\n")
        : HSRCommandResult(exitCode: 255, output: "\nError when retrieving token from sso: Token has expired and refresh failed\n")
    }
    #expect { try typed("ec2 describe-instances", "{}", host: host) } throws: { error in
      let error = error as? AWSError
      return error?.kind == .service && error?.code == "InvalidInstanceID.NotFound"
        && error?.message == "The instance ID 'i-1' does not exist"
    }
    #expect {
      try AWSPlugin.handle(
        "call", payload: try CloudPluginFixtures.payload(HSRAWSCallRequest(service: "sts", operation: "get-caller-identity")),
        run: host.run)
    } throws: { error in
      (error as? AWSError)?.kind == .credentials
    }
  }

  @Test func refusesNamesThatAreNotCLINamesAndPathsOutsideTheWorkFolder() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "{}") }
    #expect(throws: CloudCommandError.self) { try typed("ec2 --debug", "{}", host: host) }
    #expect(throws: CloudCommandError.self) {
      try typed("s3api get-object", #"{"hsr.download":"/etc/passwd"}"#, host: host)
    }
    #expect(host.commands.isEmpty)
  }

  @Test func copiesWithTheHighLevelS3CommandsAndRemovesOnlyWhenConfirmed() throws {
    let host = RecordingHost { _ in HSRCommandResult(exitCode: 0, output: "") }
    _ = try AWSPlugin.handle(
      "s3.copy", payload: try CloudPluginFixtures.payload(HSRAWSTransferRequest(source: "build/app.zip", destination: "s3://b/app.zip")),
      run: host.run)
    #expect(Array(host.commands.last?.arguments.prefix(4) ?? []) == ["s3", "cp", "build/app.zip", "s3://b/app.zip"])
    #expect {
      try AWSPlugin.handle(
        "s3.remove", payload: try CloudPluginFixtures.payload(HSRAWSTransferRequest(source: "s3://b/logs/", recursive: true)),
        run: host.run)
    } throws: { error in
      (error as? AWSError)?.kind == .confirmationRequired
    }
    #expect(host.commands.count == 1)
  }
}
