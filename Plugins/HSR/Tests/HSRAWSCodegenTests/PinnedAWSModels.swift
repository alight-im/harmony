import Foundation
@testable import HSRAWSCodegen

/// The pinned models (AWSModels/) the generator tests read: real botocore
/// models of real services, no network.
enum PinnedAWSModels {
  static var directory: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "AWSModels", directoryHint: .isDirectory)
  }

  static func store() throws -> AWSModelStore { try AWSModelStore(directory: directory) }

  /// The plan of one pinned service.
  static func plan(_ name: String) throws -> AWSServicePlan {
    var planner = AWSServicePlanner(try store().load(name))
    return planner.plan()
  }

  /// The generated script API of one pinned service.
  static func service(_ name: String) throws -> AWSCodegen.Service {
    try AWSCodegen(store: try store()).service(name)
  }
}
