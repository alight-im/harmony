// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// The arguments of an AWS call, shared by the script API and the AWS App's
/// HSR plugin, which turns them into an `aws` CLI invocation. Credentials are
/// never here: `aws` uses the computer's environment, `~/.aws` profiles and
/// SSO cache, and values that may be secret (parameter values, payloads,
/// user data) reach it on standard input, never in its argument list.
public struct HSRAWSRequest: Codable, Sendable, Equatable {
  /// The AWS region, such as `us-east-1`; the profile's region when nil.
  public var region: String?
  /// The AWS CLI profile (an SSO or credentials profile); the default chain when nil.
  public var profile: String?
  /// Resource ids, such as instance ids.
  public var ids: [String]?
  /// States to filter by.
  public var states: [String]?
  /// A name: an instance's `Name` tag, a function, a parameter or a record.
  public var name: String?
  /// An AMI id.
  public var imageId: String?
  /// An EC2 instance type.
  public var instanceType: String?
  /// How many instances to launch.
  public var count: Int?
  /// A subnet id.
  public var subnetId: String?
  /// Security group ids.
  public var securityGroupIds: [String]?
  /// An EC2 key pair.
  public var keyName: String?
  /// Instance user data, sent on standard input.
  public var userData: String?
  /// Force a stop.
  public var force: Bool?
  /// A VPC id to filter by.
  public var vpcId: String?
  /// An S3 bucket.
  public var bucket: String?
  /// A key or name prefix.
  public var prefix: String?
  /// At most this many results.
  public var limit: Int?
  /// A copy's source: an `s3://` URI or a Work-folder path.
  public var source: String?
  /// A copy's destination: an `s3://` URI or a Work-folder path.
  public var destination: String?
  /// Act on every object under a prefix.
  public var recursive: Bool?
  /// An `s3://` URI.
  public var uri: String?
  /// A presigned URL's lifetime in seconds.
  public var expiresIn: Int?
  /// A CloudWatch Logs group.
  public var group: String?
  /// A filter: a CloudWatch Logs filter pattern or a Cognito filter expression.
  public var filter: String?
  /// How many minutes back to read.
  public var sinceMinutes: Int?
  /// A Lambda payload, sent on standard input.
  public var payload: String?
  /// A Route 53 hosted zone id.
  public var zoneId: String?
  /// A DNS record type.
  public var recordType: String?
  /// DNS record values.
  public var values: [String]?
  /// A DNS TTL in seconds.
  public var ttl: Int?
  /// A Cognito user pool id.
  public var poolId: String?
  /// An SSM parameter path.
  public var path: String?
  /// Decrypt a `SecureString`.
  public var decrypt: Bool?
  /// An SSM parameter value, sent on standard input.
  public var value: String?
  /// An SSM parameter type.
  public var parameterType: String?
  /// Replace an existing parameter.
  public var overwrite: Bool?
  /// The first day (YYYY-MM-DD).
  public var start: String?
  /// The day after the last (YYYY-MM-DD).
  public var end: String?
  /// `DAILY` or `MONTHLY`.
  public var granularity: String?
  /// Split each period by service.
  public var groupByService: Bool?

  /// A request with only the fields a call needs.
  public init(
    region: String? = nil, profile: String? = nil, ids: [String]? = nil, states: [String]? = nil,
    name: String? = nil, imageId: String? = nil, instanceType: String? = nil, count: Int? = nil,
    subnetId: String? = nil, securityGroupIds: [String]? = nil, keyName: String? = nil,
    userData: String? = nil, force: Bool? = nil, vpcId: String? = nil, bucket: String? = nil,
    prefix: String? = nil, limit: Int? = nil, source: String? = nil, destination: String? = nil,
    recursive: Bool? = nil, uri: String? = nil, expiresIn: Int? = nil, group: String? = nil,
    filter: String? = nil, sinceMinutes: Int? = nil, payload: String? = nil, zoneId: String? = nil,
    recordType: String? = nil, values: [String]? = nil, ttl: Int? = nil, poolId: String? = nil,
    path: String? = nil, decrypt: Bool? = nil, value: String? = nil, parameterType: String? = nil,
    overwrite: Bool? = nil, start: String? = nil, end: String? = nil, granularity: String? = nil,
    groupByService: Bool? = nil
  ) {
    self.region = region
    self.profile = profile
    self.ids = ids
    self.states = states
    self.name = name
    self.imageId = imageId
    self.instanceType = instanceType
    self.count = count
    self.subnetId = subnetId
    self.securityGroupIds = securityGroupIds
    self.keyName = keyName
    self.userData = userData
    self.force = force
    self.vpcId = vpcId
    self.bucket = bucket
    self.prefix = prefix
    self.limit = limit
    self.source = source
    self.destination = destination
    self.recursive = recursive
    self.uri = uri
    self.expiresIn = expiresIn
    self.group = group
    self.filter = filter
    self.sinceMinutes = sinceMinutes
    self.payload = payload
    self.zoneId = zoneId
    self.recordType = recordType
    self.values = values
    self.ttl = ttl
    self.poolId = poolId
    self.path = path
    self.decrypt = decrypt
    self.value = value
    self.parameterType = parameterType
    self.overwrite = overwrite
    self.start = start
    self.end = end
    self.granularity = granularity
    self.groupByService = groupByService
  }
}
