/// Everything the emitter writes for one service: its Swift names, types,
/// functions, resources and waiters, decided by ``AWSServicePlanner``.
struct AWSServicePlan: Sendable {
  /// The model's name for the service (`ec2`).
  var modelName: String
  /// The AWS CLI's command for it (`ec2`, `s3api`).
  var cliName: String
  /// The Swift type that is the service (`EC2`); the module is
  /// `HSRAWS` + this.
  var typeName: String
  var fullName: String
  var types: [AWSPlannedType]
  var operations: [AWSPlannedOperation]
  var resources: [AWSPlannedResource]
  var waiters: [AWSPlannedWaiter]
  var extras: [String]

  /// The script module the service's API lives in.
  var moduleName: String { "HSRAWS" + typeName }
}

/// One generated type.
struct AWSPlannedType: Sendable {
  enum Kind: Sendable {
    case structure([AWSPlannedMember])
    case union([AWSPlannedMember])
    /// An open set of string values (an AWS enum, which AWS extends).
    case enumeration([(name: String, rawValue: String)])
    /// A typed string identifier (`InstanceID`).
    case identifier
  }

  var name: String
  var kind: Kind
  var documentation: String?
  var isPublic: Bool
}

/// A member of a generated structure or union.
struct AWSPlannedMember: Sendable {
  enum Storage: Sendable {
    case plain
    /// Breaks a cycle of structures holding each other.
    case indirect
  }

  var swiftName: String
  var wireName: String
  var type: AWSSwiftType
  var isOptional: Bool
  var storage: Storage
  var documentation: String?
}

/// A parameter of a generated function: one input member.
struct AWSPlannedParameter: Sendable {
  /// The member it fills.
  var member: AWSPlannedMember
  /// Unlabeled (`stopInstances(_ ids:)`) when the call reads well without one.
  var isUnlabeled: Bool
  /// The default a required parameter gets (`1` for `maxCount`), from the overrides.
  var defaultValue: String? = nil
}

/// One generated operation function.
struct AWSPlannedOperation: Sendable {
  enum Result: Sendable {
    case void
    /// The whole output structure.
    case output(String)
    /// The output's one member: its Swift name and type.
    case member(String, AWSSwiftType)
    /// An `AWSPaginated` of items, read from each page by `items`.
    case paginatedItems(element: AWSSwiftType, page: String, items: String)
    /// An `AWSPaginated` of whole pages.
    case paginatedPages(page: String)
  }

  struct Pagination: Sendable {
    /// The input member the token goes to.
    var inputToken: String
    /// The Swift expression reading the next token from a page (`$0`).
    var nextToken: String
  }

  var awsName: String
  var cliName: String
  var functionName: String
  var verbStripped: Bool
  var documentation: String?
  var parameters: [AWSPlannedParameter]
  /// The input structure's type, nil when the operation takes none.
  var inputType: String?
  /// The output structure's type, nil when it answers nothing.
  var outputType: String?
  var result: Result
  var pagination: Pagination?
  var isDestructive: Bool
  var isDeprecated: Bool
  /// The output member AWS streams to a file (`Body`), downloaded to `to file:`.
  var downloads: Bool
  /// The CLI argument (`--body`) a streamed input reads from `from file:`.
  var uploadArgument: String?
}

/// A resource the API reaches through a handle (`ec2.instance(id)`).
struct AWSPlannedResource: Sendable {
  struct Method: Sendable {
    var name: String
    var operation: AWSPlannedOperation
    /// The input member the handle's identifier fills.
    var identifier: AWSPlannedMember
    /// Whether that member is a list the identifier goes into alone.
    var identifierIsList: Bool
  }

  struct Condition: Sendable {
    var name: String
    var waiter: AWSPlannedWaiter
    var identifier: AWSPlannedMember
    var identifierIsList: Bool
  }

  /// `Instance`: the handle is `InstanceHandle`, the accessor `instance(_:)`.
  var name: String
  var accessor: String?
  var identifierType: AWSSwiftType
  var methods: [Method]
  var conditions: [Condition]
}

/// One waiter: `waitUntilInstanceRunning(…)`.
struct AWSPlannedWaiter: Sendable {
  var awsName: String
  var cliName: String
  var functionName: String
  var operation: AWSPlannedOperation
  var timeoutSeconds: Int
  var documentation: String
}
