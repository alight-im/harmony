import Foundation
import HSRAppPackage

/// The AWS generator: every AWS service the pinned CLI knows, as one group
/// of the AWS App's script interface (PLUGIN_ARCHITECTURE.md, Harmony's
/// Apps, AWS), written as interface data that `hsr-package` takes as is.
public struct AWSCodegen: Sendable {
  public let store: AWSModelStore

  public init(store: AWSModelStore) {
    self.store = store
  }

  /// One service's part of the interface.
  public struct Service: Sendable {
    public var group: HSRScriptInterface.Group
    public var functions: [HSRScriptInterface.Function]
    public var types: [HSRScriptInterface.DataType]
    public var operationCount: Int
    public var waiterCount: Int
  }

  /// The service `name` (the model's name: `ec2`, `s3`).
  public func service(_ name: String) throws -> Service {
    var planner = AWSServicePlanner(try store.load(name))
    let plan = planner.plan()
    let part = AWSInterfaceEmitter(plan: plan).part()
    return Service(
      group: part.group, functions: part.functions, types: part.types, operationCount: plan.operations.count,
      waiterCount: plan.waiters.count)
  }

  /// The interface part of `services`, for the module `module`: their
  /// groups, functions and types, in order.
  public static func interface(module: String, services: [Service]) -> HSRScriptInterface {
    HSRScriptInterface(
      module: module, groups: services.map(\.group), functions: services.flatMap(\.functions),
      types: services.flatMap(\.types))
  }
}
