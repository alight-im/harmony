import HarmonyHSR

/// What `aws sts`, `s3api`, `logs`, `lambda`, `route53`, `cognito-idp`,
/// `lightsail`, `ssm` and `ce` answer, as far as the plugin reads it.
enum AWSServiceOutput {
  struct CallerIdentity: Decodable {
    var account: String
    var arn: String
    var userId: String
  }

  struct Bucket: Decodable { var name: String; var creationDate: String? }
  struct ListBuckets: Decodable { var buckets: [Bucket]? }

  struct Object: Decodable {
    var key: String
    var size: Int?
    var lastModified: String?
    var eTag: String?
    var storageClass: String?
  }

  struct ListObjects: Decodable { var contents: [Object]? }

  struct LogGroup: Decodable {
    var logGroupName: String
    var creationTime: Int?
    var storedBytes: Int?
    var retentionInDays: Int?
  }

  struct DescribeLogGroups: Decodable { var logGroups: [LogGroup]? }

  struct LogEvent: Decodable {
    var logStreamName: String?
    var timestamp: Int
    var message: String
  }

  struct FilterLogEvents: Decodable { var events: [LogEvent]? }

  struct LambdaFunction: Decodable {
    var functionName: String
    var functionArn: String
    var runtime: String?
    var handler: String?
    var memorySize: Int?
    var timeout: Int?
    var lastModified: String?
    var codeSize: Int?
  }

  struct ListFunctions: Decodable { var functions: [LambdaFunction]? }

  struct InvokeMetadata: Decodable {
    var statusCode: Int
    var executedVersion: String?
    var functionError: String?
  }

  struct ZoneConfig: Decodable { var privateZone: Bool? }

  struct HostedZone: Decodable {
    var id: String
    var name: String
    var config: ZoneConfig?
    var resourceRecordSetCount: Int?
  }

  struct ListHostedZones: Decodable { var hostedZones: [HostedZone]? }

  struct RecordValue: Decodable { var value: String }
  struct AliasTarget: Decodable { var dnsName: String? }

  struct RecordSet: Decodable {
    var name: String
    var type: String
    var ttl: Int?
    var resourceRecords: [RecordValue]?
    var aliasTarget: AliasTarget?
  }

  struct ListRecordSets: Decodable { var resourceRecordSets: [RecordSet]? }

  struct ChangeInfo: Decodable { var id: String; var status: String; var submittedAt: String? }
  struct ChangeRecordSets: Decodable { var changeInfo: ChangeInfo }

  struct UserPool: Decodable {
    var id: String
    var name: String
    var creationDate: String?
    var lastModifiedDate: String?
  }

  struct ListUserPools: Decodable { var userPools: [UserPool]? }

  struct Attribute: Decodable { var name: String; var value: String? }

  struct User: Decodable {
    var username: String
    var attributes: [Attribute]?
    var userCreateDate: String?
    var enabled: Bool?
    var userStatus: String?
  }

  struct ListUsers: Decodable { var users: [User]? }

  struct LightsailState: Decodable { var name: String? }
  struct LightsailLocation: Decodable { var availabilityZone: String? }

  struct LightsailInstance: Decodable {
    var name: String
    var state: LightsailState?
    var blueprintId: String?
    var bundleId: String?
    var publicIpAddress: String?
    var privateIpAddress: String?
    var ipv6Addresses: [String]?
    var location: LightsailLocation?
    var createdAt: String?
  }

  struct GetLightsailInstances: Decodable { var instances: [LightsailInstance]? }

  struct Parameter: Decodable {
    var name: String
    var type: String
    var value: String?
    var version: Int?
    var lastModifiedDate: String?

    /// The parameter, its value kept only when `reveal` or it is not a
    /// `SecureString`.
    func record(reveal: Bool) -> HSRAWSParameter {
      HSRAWSParameter(
        name: name, type: type, value: type == "SecureString" && !reveal ? nil : value, version: version,
        lastModified: lastModifiedDate)
    }
  }

  struct GetParametersByPath: Decodable { var parameters: [Parameter]? }
  struct GetParameter: Decodable { var parameter: Parameter }
  struct PutParameter: Decodable { var version: Int; var tier: String? }

  struct TimePeriod: Decodable { var start: String; var end: String }
  struct Amount: Decodable { var amount: String; var unit: String? }
  struct CostMetrics: Decodable { var unblendedCost: Amount? }
  struct CostGroup: Decodable { var keys: [String]?; var metrics: CostMetrics? }

  struct CostResult: Decodable {
    var timePeriod: TimePeriod
    var total: CostMetrics?
    var groups: [CostGroup]?
    var estimated: Bool?

    var record: HSRAWSCostPeriod {
      let groups = (self.groups ?? []).map {
        HSRAWSCostGroup(
          key: ($0.keys ?? []).joined(separator: ", "), amount: Double($0.metrics?.unblendedCost?.amount ?? "") ?? 0)
      }
      let total = self.total?.unblendedCost.flatMap { Double($0.amount) } ?? groups.reduce(0) { $0 + $1.amount }
      let unit = self.total?.unblendedCost?.unit ?? self.groups?.first?.metrics?.unblendedCost?.unit ?? "USD"
      return HSRAWSCostPeriod(
        start: timePeriod.start, end: timePeriod.end, total: total, unit: unit, groups: groups,
        estimated: estimated ?? false)
    }
  }

  struct CostAndUsage: Decodable { var resultsByTime: [CostResult]? }
}
