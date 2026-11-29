import Foundation

/// The AWS generator: every AWS service the pinned CLI knows, as one group
/// of the AWS App's declared script API (PLUGIN_ARCHITECTURE.md, Harmony's
/// Apps, AWS), which `hsr-package` turns into the App's interface.
public struct AWSCodegen: Sendable {
  public let store: AWSModelStore

  public init(store: AWSModelStore) {
    self.store = store
  }

  /// One service's generated script API.
  public struct Service: Sendable {
    /// The service's Swift type and group: `EC2`.
    public var typeName: String
    /// Its file: name and Swift source.
    public var file: (name: String, source: String)
    public var operationCount: Int
    public var waiterCount: Int
  }

  /// The service `name` (the model's name: `ec2`, `s3`).
  public func service(_ name: String) throws -> Service {
    let models = try store.load(name)
    var planner = AWSServicePlanner(models)
    let plan = planner.plan()
    let emitter = AWSStubEmitter(plan: plan, version: try store.version())
    return Service(
      typeName: plan.typeName, file: emitter.file(), operationCount: plan.operations.count,
      waiterCount: plan.waiters.count)
  }
}
