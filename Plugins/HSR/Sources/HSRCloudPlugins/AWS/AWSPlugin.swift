import Foundation
import HarmonyHSR

/// The AWS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): turns
/// each `HSRAWS` operation into an `aws` CLI process and its JSON into the
/// typed values the script decodes. `run` runs one process on the host; the
/// plugin passes `HSRProcess.run`, tests a stub with recorded output. `now`
/// is when "the last N minutes" end.
public enum AWSPlugin {
  /// Answers `operation` for the `HSRAWSRequest` in `payload`, as JSON.
  public static func handle(
    _ operation: String, payload: Data, now: Date = Date(),
    run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> Data {
    let request = try JSONDecoder().decode(HSRAWSRequest.self, from: payload)
    let aws = try AWSCommandLine(request, run: run)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    func answer<Value: Encodable>(_ value: Value) throws -> Data { try encoder.encode(value) }
    func limit(_ fallback: Int, _ maximum: Int = 1000) -> String { String(max(1, min(request.limit ?? fallback, maximum))) }
    func ids() throws -> [String] {
      let ids = try (request.ids ?? []).map { try CloudArgument.name($0, "instance id") }
      guard !ids.isEmpty else { throw CloudCommandError.missingArgument("at least one instance id") }
      return ids
    }

    switch operation {
    case "identity":
      let identity = try aws.decode(AWSServiceOutput.CallerIdentity.self, ["sts", "get-caller-identity"])
      return try answer(HSRAWSIdentity(account: identity.account, arn: identity.arn, userId: identity.userId))

    case "ec2.instances":
      var arguments = ["ec2", "describe-instances", "--max-items", limit(200)]
      let explicit = try (request.ids ?? []).map { try CloudArgument.name($0, "instance id") }
      if !explicit.isEmpty { arguments += ["--instance-ids"] + explicit }
      var filters: [[String: Any]] = []
      if let states = request.states, !states.isEmpty { filters.append(["Name": "instance-state-name", "Values": states]) }
      if let name = request.name { filters.append(["Name": "tag:Name", "Values": [try CloudArgument.plain(name, "name")]]) }
      if !filters.isEmpty { arguments += ["--filters", try json(filters)] }
      let output = try aws.decode(AWSEC2Output.DescribeInstances.self, arguments)
      return try answer((output.reservations ?? []).flatMap { ($0.instances ?? []).map(\.record) })
    case "ec2.run":
      var arguments = [
        "ec2", "run-instances", "--image-id", try CloudArgument.name(request.imageId, "image id"),
        "--instance-type", try CloudArgument.name(request.instanceType, "instance type"),
        "--count", String(max(1, min(request.count ?? 1, 50))),
      ]
      if let subnet = request.subnetId { arguments += ["--subnet-id", try CloudArgument.name(subnet, "subnet id")] }
      let groups = try (request.securityGroupIds ?? []).map { try CloudArgument.name($0, "security group id") }
      if !groups.isEmpty { arguments += ["--security-group-ids"] + groups }
      if let key = request.keyName { arguments += ["--key-name", try CloudArgument.plain(key, "key name")] }
      if let name = request.name {
        let tags: [[String: Any]] = [
          ["ResourceType": "instance", "Tags": [["Key": "Name", "Value": try CloudArgument.plain(name, "name")]]]
        ]
        arguments += ["--tag-specifications", try json(tags)]
      }
      var input: Data?
      if let userData = request.userData {
        arguments += ["--user-data", "file:///dev/stdin"]
        input = Data(userData.utf8)
      }
      let output = try aws.decode(AWSEC2Output.RunInstances.self, arguments, input: input)
      return try answer((output.instances ?? []).map(\.record))
    case "ec2.start":
      return try answer(aws.decode(AWSEC2Output.StateChanges.self, ["ec2", "start-instances", "--instance-ids"] + ids()).all.map(\.record))
    case "ec2.stop":
      let force = request.force == true ? ["--force"] : []
      return try answer(aws.decode(AWSEC2Output.StateChanges.self, ["ec2", "stop-instances", "--instance-ids"] + ids() + force).all.map(\.record))
    case "ec2.terminate":
      return try answer(aws.decode(AWSEC2Output.StateChanges.self, ["ec2", "terminate-instances", "--instance-ids"] + ids()).all.map(\.record))
    case "ec2.vpcs":
      return try answer((aws.decode(AWSEC2Output.DescribeVPCs.self, ["ec2", "describe-vpcs"]).vpcs ?? []).map(\.record))
    case "ec2.subnets":
      return try answer((aws.decode(AWSEC2Output.DescribeSubnets.self, ["ec2", "describe-subnets"] + vpcFilter(request)).subnets ?? []).map(\.record))
    case "ec2.securityGroups":
      let output = try aws.decode(AWSEC2Output.DescribeSecurityGroups.self, ["ec2", "describe-security-groups"] + vpcFilter(request))
      return try answer((output.securityGroups ?? []).map(\.record))

    case "s3.buckets":
      let output = try aws.decode(AWSServiceOutput.ListBuckets.self, ["s3api", "list-buckets"])
      return try answer((output.buckets ?? []).map { HSRAWSBucket(name: $0.name, creationDate: $0.creationDate) })
    case "s3.objects":
      var arguments = ["s3api", "list-objects-v2", "--bucket", try CloudArgument.name(request.bucket, "bucket"), "--max-items", limit(200)]
      if let prefix = request.prefix, !prefix.isEmpty { arguments += ["--prefix", try CloudArgument.plain(prefix, "prefix")] }
      let output = try aws.decode(AWSServiceOutput.ListObjects.self, arguments)
      return try answer((output.contents ?? []).map {
        HSRAWSObject(key: $0.key, size: $0.size ?? 0, lastModified: $0.lastModified, eTag: $0.eTag, storageClass: $0.storageClass)
      })
    case "s3.copy":
      var arguments = ["s3", "cp", try s3Side(request.source, "source"), try s3Side(request.destination, "destination")]
      if request.recursive == true { arguments.append("--recursive") }
      let output = try aws.output(arguments + ["--only-show-errors"], timeoutSeconds: 900)
      return try answer(HSRCommandResult(exitCode: 0, output: output))
    case "s3.presign":
      let expires = max(1, min(request.expiresIn ?? 3600, 7 * 24 * 3600))
      let output = try aws.output(["s3", "presign", try s3URI(request.uri), "--expires-in", String(expires)])
      return try answer(output.trimmingCharacters(in: .whitespacesAndNewlines))
    case "s3.remove":
      var arguments = ["s3", "rm", try s3URI(request.uri)]
      if request.recursive == true { arguments.append("--recursive") }
      return try answer(HSRCommandResult(exitCode: 0, output: try aws.output(arguments, timeoutSeconds: 900)))

    case "logs.groups":
      var arguments = ["logs", "describe-log-groups", "--max-items", limit(100)]
      if let prefix = request.prefix, !prefix.isEmpty { arguments += ["--log-group-name-prefix", try CloudArgument.plain(prefix, "prefix")] }
      let output = try aws.decode(AWSServiceOutput.DescribeLogGroups.self, arguments)
      return try answer((output.logGroups ?? []).map {
        HSRAWSLogGroup(name: $0.logGroupName, creationTime: $0.creationTime, storedBytes: $0.storedBytes, retentionInDays: $0.retentionInDays)
      })
    case "logs.events":
      let minutes = max(1, min(request.sinceMinutes ?? 15, 60 * 24 * 14))
      let start = Int((now.timeIntervalSince1970 - Double(minutes * 60)) * 1000)
      var arguments = [
        "logs", "filter-log-events", "--log-group-name", try CloudArgument.plain(request.group, "log group"),
        "--start-time", String(start), "--max-items", limit(200, 5000),
      ]
      if let filter = request.filter, !filter.isEmpty { arguments += ["--filter-pattern", try CloudArgument.plain(filter, "filter")] }
      let output = try aws.decode(AWSServiceOutput.FilterLogEvents.self, arguments)
      return try answer((output.events ?? []).map {
        HSRAWSLogEvent(stream: $0.logStreamName ?? "", timestamp: $0.timestamp, message: $0.message)
      })

    case "lambda.functions":
      let output = try aws.decode(AWSServiceOutput.ListFunctions.self, ["lambda", "list-functions", "--max-items", limit(200)])
      return try answer((output.functions ?? []).map {
        HSRAWSLambdaFunction(
          name: $0.functionName, arn: $0.functionArn, runtime: $0.runtime, handler: $0.handler,
          memorySize: $0.memorySize, timeout: $0.timeout, lastModified: $0.lastModified, codeSize: $0.codeSize)
      })
    case "lambda.invoke":
      let arguments = [
        "lambda", "invoke", "--function-name", try CloudArgument.plain(request.name, "function name"),
        "--payload", "fileb:///dev/stdin", "/dev/stdout",
      ]
      let output = try aws.output(arguments, input: Data((request.payload ?? "{}").utf8), timeoutSeconds: 960)
      return try answer(lambdaInvocation(output))

    case "route53.zones":
      let output = try aws.decode(AWSServiceOutput.ListHostedZones.self, ["route53", "list-hosted-zones"])
      return try answer((output.hostedZones ?? []).map {
        HSRAWSHostedZone(
          id: zoneID($0.id), name: $0.name, isPrivate: $0.config?.privateZone ?? false, recordCount: $0.resourceRecordSetCount)
      })
    case "route53.records":
      let arguments = [
        "route53", "list-resource-record-sets", "--hosted-zone-id", try CloudArgument.name(request.zoneId, "zone id"),
        "--max-items", limit(300, 5000),
      ]
      let output = try aws.decode(AWSServiceOutput.ListRecordSets.self, arguments)
      return try answer((output.resourceRecordSets ?? []).map {
        HSRAWSRecordSet(
          name: $0.name, type: $0.type, ttl: $0.ttl, values: ($0.resourceRecords ?? []).map(\.value),
          aliasTarget: $0.aliasTarget?.dnsName)
      })
    case "route53.upsert", "route53.delete":
      let batch: [String: Any] = [
        "Changes": [[
          "Action": operation == "route53.upsert" ? "UPSERT" : "DELETE",
          "ResourceRecordSet": [
            "Name": try CloudArgument.plain(request.name, "record name"),
            "Type": try CloudArgument.name(request.recordType, "record type"),
            "TTL": max(0, request.ttl ?? 300),
            "ResourceRecords": (request.values ?? []).map { ["Value": $0] },
          ],
        ]]
      ]
      guard !(request.values ?? []).isEmpty else { throw CloudCommandError.missingArgument("at least one record value") }
      let arguments = [
        "route53", "change-resource-record-sets", "--hosted-zone-id", try CloudArgument.name(request.zoneId, "zone id"),
        "--change-batch", "file:///dev/stdin",
      ]
      let info = try aws.decode(AWSServiceOutput.ChangeRecordSets.self, arguments, input: try JSONSerialization.data(withJSONObject: batch)).changeInfo
      return try answer(HSRAWSChange(id: changeID(info.id), status: info.status, submittedAt: info.submittedAt))

    case "cognito.pools":
      let output = try aws.decode(AWSServiceOutput.ListUserPools.self, ["cognito-idp", "list-user-pools", "--max-results", "60"])
      return try answer((output.userPools ?? []).map {
        HSRAWSUserPool(id: $0.id, name: $0.name, creationDate: $0.creationDate, lastModifiedDate: $0.lastModifiedDate)
      })
    case "cognito.users":
      var arguments = [
        "cognito-idp", "list-users", "--user-pool-id", try CloudArgument.name(request.poolId, "user pool id"),
        "--max-items", limit(60),
      ]
      if let filter = request.filter, !filter.isEmpty { arguments += ["--filter", try CloudArgument.plain(filter, "filter")] }
      let output = try aws.decode(AWSServiceOutput.ListUsers.self, arguments)
      return try answer((output.users ?? []).map { user in
        let attributes = Dictionary(
          (user.attributes ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { _, last in last })
        return HSRAWSCognitoUser(
          username: user.username, email: attributes["email"], status: user.userStatus, enabled: user.enabled ?? true,
          created: user.userCreateDate, attributes: attributes)
      })

    case "lightsail.instances":
      let output = try aws.decode(AWSServiceOutput.GetLightsailInstances.self, ["lightsail", "get-instances"])
      return try answer((output.instances ?? []).map {
        HSRAWSLightsailInstance(
          name: $0.name, state: $0.state?.name, blueprintId: $0.blueprintId, bundleId: $0.bundleId,
          publicIp: $0.publicIpAddress, privateIp: $0.privateIpAddress, ipv6Addresses: $0.ipv6Addresses ?? [],
          availabilityZone: $0.location?.availabilityZone, createdAt: $0.createdAt)
      })

    case "ssm.parameters":
      var arguments = [
        "ssm", "get-parameters-by-path", "--path", try CloudArgument.plain(request.path ?? "/", "path"),
        "--no-with-decryption", "--max-items", limit(200),
      ]
      if request.recursive != false { arguments.append("--recursive") }
      let output = try aws.decode(AWSServiceOutput.GetParametersByPath.self, arguments)
      return try answer((output.parameters ?? []).map { $0.record(reveal: false) })
    case "ssm.get":
      let decrypt = request.decrypt == true
      let arguments = [
        "ssm", "get-parameter", "--name", try CloudArgument.plain(request.name, "parameter name"),
        decrypt ? "--with-decryption" : "--no-with-decryption",
      ]
      return try answer(aws.decode(AWSServiceOutput.GetParameter.self, arguments).parameter.record(reveal: decrypt))
    case "ssm.put":
      guard let value = request.value else { throw CloudCommandError.missingArgument("a value") }
      let type = request.parameterType ?? "SecureString"
      guard ["String", "StringList", "SecureString"].contains(type) else {
        throw CloudCommandError.invalidArgument(name: "type", value: type, reason: "use String, StringList or SecureString")
      }
      let input: [String: Any] = [
        "Name": try CloudArgument.plain(request.name, "parameter name"), "Value": value, "Type": type,
        "Overwrite": request.overwrite == true,
      ]
      let output = try aws.decode(
        AWSServiceOutput.PutParameter.self, ["ssm", "put-parameter", "--cli-input-json", "file:///dev/stdin"],
        input: try JSONSerialization.data(withJSONObject: input))
      return try answer(HSRAWSParameterVersion(version: output.version, tier: output.tier))

    case "ce.summary":
      let start = try day(request.start, "start")
      let end = try day(request.end, "end")
      let granularity = request.granularity ?? "MONTHLY"
      guard ["DAILY", "MONTHLY"].contains(granularity) else {
        throw CloudCommandError.invalidArgument(name: "granularity", value: granularity, reason: "use DAILY or MONTHLY")
      }
      var arguments = [
        "ce", "get-cost-and-usage", "--time-period", "Start=\(start),End=\(end)", "--granularity", granularity,
        "--metrics", "UnblendedCost",
      ]
      if request.groupByService != false { arguments += ["--group-by", "Type=DIMENSION,Key=SERVICE"] }
      // Cost Explorer answers only in us-east-1.
      let output = try aws.decode(AWSServiceOutput.CostAndUsage.self, arguments, region: "us-east-1")
      return try answer((output.resultsByTime ?? []).map(\.record))
    default:
      throw CloudCommandError.unsupported(app: "AWS", operation: operation)
    }
  }

  /// `value` as one JSON argument, such as `--filters`.
  private static func json(_ value: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: value, options: .sortedKeys), as: UTF8.self)
  }

  private static func vpcFilter(_ request: HSRAWSRequest) throws -> [String] {
    guard let vpc = request.vpcId else { return [] }
    return ["--filters", try json([["Name": "vpc-id", "Values": [try CloudArgument.name(vpc, "VPC id")]]])]
  }

  private static func s3URI(_ value: String?) throws -> String {
    let uri = try CloudArgument.plain(value, "S3 URI")
    guard uri.hasPrefix("s3://"), uri.count > 5 else {
      throw CloudCommandError.invalidArgument(name: "S3 URI", value: uri, reason: "it must start with s3://")
    }
    return uri
  }

  /// One side of `aws s3 cp`: an `s3://` URI or a Work-folder path.
  private static func s3Side(_ value: String?, _ name: String) throws -> String {
    if let value, value.hasPrefix("s3://") { return try s3URI(value) }
    return try CloudArgument.workPath(value, name)
  }

  private static func day(_ value: String?, _ name: String) throws -> String {
    let day = try CloudArgument.plain(value, name)
    let parts = day.split(separator: "-")
    guard parts.count == 3, parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else {
      throw CloudCommandError.invalidArgument(name: name, value: day, reason: "use YYYY-MM-DD")
    }
    return day
  }

  /// `/hostedzone/Z123` → `Z123`.
  static func zoneID(_ id: String) -> String {
    id.hasPrefix("/hostedzone/") ? String(id.dropFirst("/hostedzone/".count)) : id
  }

  /// `/change/C123` → `C123`.
  static func changeID(_ id: String) -> String {
    id.hasPrefix("/change/") ? String(id.dropFirst("/change/".count)) : id
  }

  /// `aws lambda invoke … /dev/stdout` prints the function's payload, then
  /// the call's metadata as JSON (`{"StatusCode": 200, …}`).
  static func lambdaInvocation(_ output: String) throws -> HSRAWSLambdaInvocation {
    guard let start = output.range(of: "{\n    \"StatusCode\"", options: .backwards)
      ?? output.range(of: "{\"StatusCode\"", options: .backwards)
    else {
      throw CloudCommandError.unexpectedOutput(
        tool: "aws", command: "lambda invoke", reason: "no StatusCode metadata in \"\(output.suffix(200))\"")
    }
    let metadata = try AWSCommandLine.decode(
      AWSServiceOutput.InvokeMetadata.self, from: String(output[start.lowerBound...]), command: "lambda invoke")
    return HSRAWSLambdaInvocation(
      statusCode: metadata.statusCode, executedVersion: metadata.executedVersion, functionError: metadata.functionError,
      payload: String(output[..<start.lowerBound]))
  }
}
