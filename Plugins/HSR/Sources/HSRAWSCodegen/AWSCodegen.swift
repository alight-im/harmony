import Foundation
import HSRAWSCatalog

/// The AWS generator: every AWS service the pinned CLI knows, as an
/// idiomatic Swift module for Work scripts and as tools in the HSR tool list.
public struct AWSCodegen: Sendable {
  public let store: AWSModelStore

  public init(store: AWSModelStore) {
    self.store = store
  }

  /// One generated service module.
  public struct Module: Sendable {
    /// The module's name: `HSRAWSEC2`.
    public var name: String
    /// The service's Swift type: `EC2`.
    public var serviceType: String
    /// File name → Swift source.
    public var files: [(name: String, source: String)]
    /// Its tools.
    public var tools: [AWSToolEntry]
    public var operationCount: Int
    public var waiterCount: Int
  }

  /// The module of the service `name` (the model's name: `ec2`, `s3`).
  public func module(_ name: String) throws -> Module {
    let models = try store.load(name)
    var planner = AWSServicePlanner(models)
    let plan = planner.plan()
    let emitter = AWSSwiftEmitter(plan: plan, version: try store.version())
    return Module(
      name: plan.moduleName, serviceType: plan.typeName, files: emitter.files(),
      tools: AWSToolEmitter(plan: plan, emitter: emitter).tools(), operationCount: plan.operations.count,
      waiterCount: plan.waiters.count)
  }

  /// Every service's module name → its model name: what `import
  /// HSRAWSEC2` asks for. Reads only the services' metadata names.
  public func moduleNames() throws -> [String: String] {
    var result: [String: String] = [:]
    for name in try store.serviceNames() {
      let models = try store.load(name)
      result["HSRAWS" + AWSServicePlanner.serviceTypeName(models)] = name
    }
    return result
  }
}

/// Turns a plan into its tools: one per operation and per waiter.
struct AWSToolEmitter {
  let plan: AWSServicePlan
  let emitter: AWSSwiftEmitter

  func tools() -> [AWSToolEntry] {
    var handles: [String: String] = [:]
    for resource in plan.resources {
      let accessor = resource.accessor.map { "\(plan.typeName.lowercased()).\($0)(…)" } ?? "\(plan.typeName).\(resource.name)Handle"
      for method in resource.methods where handles[method.operation.awsName] == nil {
        handles[method.operation.awsName] = "\(accessor).\(method.name)(…)"
      }
    }
    var tools = plan.operations.map { operation -> AWSToolEntry in
      var description = operation.documentation ?? "Calls AWS \(plan.typeName) \(operation.awsName)."
      if operation.isDestructive { description = "Destructive: pass confirmed: true only after the person agreed. " + description }
      if case .paginatedItems = operation.result { description += " Answers an AWSPaginated sequence: iterate it or collect() it." }
      if case .paginatedPages = operation.result { description += " Answers an AWSPaginated sequence of pages: iterate it or collect() it." }
      if let handle = handles[operation.awsName] { description += " Also \(handle)." }
      description += " (import \(plan.moduleName); aws \(plan.cliName) \(operation.cliName))"
      return AWSToolEntry(
        name: "\(plan.typeName).\(operation.functionName)", service: plan.typeName, modelName: plan.modelName,
        cliService: plan.cliName, operation: operation.awsName, cliOperation: operation.cliName,
        header: emitter.signature(operation),
        description: description, isDestructive: operation.isDestructive)
    }
    tools += plan.waiters.map { waiter in
      AWSToolEntry(
        name: "\(plan.typeName).\(waiter.functionName)", service: plan.typeName, modelName: plan.modelName,
        cliService: plan.cliName, operation: waiter.awsName, cliOperation: waiter.cliName,
        header: emitter.waiterSignature(waiter),
        description: waiter.documentation + " (import \(plan.moduleName); aws \(plan.cliName) wait \(waiter.cliName))",
        isDestructive: false)
    }
    return tools
  }
}
