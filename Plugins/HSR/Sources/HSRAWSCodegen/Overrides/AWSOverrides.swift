/// The hand-made overrides (``AWSServiceOverride``) for the services used
/// most; every other service is generated from its model alone.
enum AWSOverrides {
  static func override(for service: String) -> AWSServiceOverride {
    table[service] ?? AWSServiceOverride()
  }

  static let table: [String: AWSServiceOverride] = [
    "ec2": AWSServiceOverride(
      operationNames: ["RunInstances": "launchInstances"],
      resultKeys: ["DescribeInstances": "Reservations[].Instances"],
      defaults: ["RunInstances": ["MaxCount": "1", "MinCount": "1"]]),
    "s3": AWSServiceOverride(
      resources: [.init(name: "Bucket", member: "Bucket")],
      operationNames: ["ListObjectsV2": "objects", "ListObjects": "objectsV1", "GetObject": "download", "PutObject": "putObject"]),
    "iam": AWSServiceOverride(resources: [
      .init(name: "User", member: "UserName"), .init(name: "Role", member: "RoleName"),
      .init(name: "Group", member: "GroupName"), .init(name: "Policy", member: "PolicyArn"),
    ]),
    "lambda": AWSServiceOverride(resources: [.init(name: "Function", member: "FunctionName")]),
    "logs": AWSServiceOverride(
      resources: [.init(name: "LogGroup", member: "logGroupName")],
      operationNames: ["FilterLogEvents": "events"]),
    "cloudwatch": AWSServiceOverride(resources: [.init(name: "Alarm", member: "AlarmName")]),
    "route53": AWSServiceOverride(resources: [.init(name: "HostedZone", member: "HostedZoneId")]),
    "dynamodb": AWSServiceOverride(resources: [.init(name: "Table", member: "TableName")]),
    "sqs": AWSServiceOverride(resources: [.init(name: "Queue", member: "QueueUrl")]),
    "sns": AWSServiceOverride(resources: [.init(name: "Topic", member: "TopicArn")]),
    "ecs": AWSServiceOverride(resources: [.init(name: "Cluster", member: "cluster")]),
    "rds": AWSServiceOverride(resources: [
      .init(name: "DBInstance", member: "DBInstanceIdentifier"), .init(name: "DBCluster", member: "DBClusterIdentifier"),
    ]),
    "cloudformation": AWSServiceOverride(resources: [.init(name: "Stack", member: "StackName")]),
    "sts": AWSServiceOverride(),
    "ssm": AWSServiceOverride(operationNames: ["GetParametersByPath": "parameters", "GetParameters": "parametersNamed"]),
    "secretsmanager": AWSServiceOverride(resources: [.init(name: "Secret", member: "SecretId")]),
    "ce": AWSServiceOverride(operationNames: ["GetCostAndUsage": "costAndUsage"]),
  ]
}
