/// One named queue. Redrive targets are logical queue names in the same stack.
public struct HSRACSStackQueue: Codable, Equatable, Sendable {
  public var name: String
  public var visibilityTimeout: Int
  public var maxReceive: Int
  public var deadLetter: String?

  public init(_ name: String, visibilityTimeout: Int = 30, maxReceive: Int = 5, deadLetter: String? = nil) {
    self.name = name
    self.visibilityTimeout = visibilityTimeout
    self.maxReceive = maxReceive
    self.deadLetter = deadLetter
  }
}

/// Declarative desired state. An empty definition releases all bindings without deleting data.
public struct HSRACSStackDefinition: Codable, Equatable, Sendable {
  public var queues: [HSRACSStackQueue]
  public var topics: [String]

  /// Optional service account ARN for continuous repair. Keep nil for manual operation.
  public var role: String?

  public init(queues: [HSRACSStackQueue] = [], topics: [String] = [], role: String? = nil) {
    self.role = role
    self.queues = queues
    self.topics = topics
  }
}

/// The effect of one plan on a logical resource and its existing binding, if any.
public struct HSRACSStackBinding: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case queue, topic }
  public enum Change: String, Codable, Sendable { case create, update, keep, release }
  public let name: String
  public let kind: Kind
  public let change: Change
  public let resourceID: String?
  public let resourceName: String?

  public init(name: String, kind: Kind, change: Change, resourceID: String?, resourceName: String?) {
    self.name = name
    self.kind = kind
    self.change = change
    self.resourceID = resourceID
    self.resourceName = resourceName
  }
}

/// A preview carries the observed revision. A saved version carries the committed revision.
public struct HSRACSStackVersion: Codable, Equatable, Sendable {
  public let project: String
  public let region: String
  public let name: String
  public let revision: Int
  public let paused: Bool
  public let definition: HSRACSStackDefinition
  public let bindings: [HSRACSStackBinding]
  /// Unix seconds of the last commit. Zero for a new stack's preview.
  public let updated: Int

  public init(project: String, region: String, name: String, revision: Int, paused: Bool,
              definition: HSRACSStackDefinition, bindings: [HSRACSStackBinding], updated: Int) {
    self.project = project
    self.region = region
    self.name = name
    self.revision = revision
    self.paused = paused
    self.definition = definition
    self.bindings = bindings
    self.updated = updated
  }
}

extension HSRACS {
  /// Lists names in one regional stack directory.
  public static func stacks(project: String, region: String? = nil, on machine: String? = nil) throws -> [String] {
    try call("stacks.list", HSRACSRequest(region: region, project: project), on: machine)
  }

  /// Shows the saved definition and drift against live bindings.
  public static func stack(_ name: String, project: String, region: String? = nil, on machine: String? = nil) throws -> HSRACSStackVersion {
    try call("stacks.show", HSRACSRequest(region: region, project: project, name: name), on: machine)
  }

  /// Page back using the oldest revision in the last response.
  public static func stackHistory(_ name: String, project: String, before: Int? = nil, region: String? = nil,
                                  on machine: String? = nil) throws -> [HSRACSStackVersion] {
    var request = HSRACSRequest(region: region, project: project, name: name)
    request.beforeRevision = before
    return try call("stacks.history", request, on: machine)
  }

  /// Use an earlier definition to roll back, or the current one to pause, resume or repair drift.
  public static func planStack(_ name: String, project: String, definition: HSRACSStackDefinition, paused: Bool = false,
                               region: String? = nil, on machine: String? = nil) throws -> HSRACSStackVersion {
    var request = HSRACSRequest(region: region, project: project, name: name)
    request.stackDefinition = definition
    request.stackPaused = paused
    return try call("stacks.plan", request, on: machine)
  }

  /// Commits a reviewed preview. Releasing a binding retains its underlying resource.
  public static func deployStack(_ plan: HSRACSStackVersion, confirmingRelease: Bool = false,
                                 on machine: String? = nil) throws -> HSRACSStackVersion {
    var request = HSRACSRequest(region: plan.region, project: plan.project, name: plan.name)
    request.stackPlan = plan
    request.confirmingRelease = confirmingRelease
    return try call("stacks.deploy", request, on: machine)
  }
}
