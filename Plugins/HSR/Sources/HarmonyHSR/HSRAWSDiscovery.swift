#if os(macOS) || os(Linux)
import Foundation
import HSRAWSCatalog
import HSRToolList

/// Answers `HSRAWS.services()`, `operations(service:)` and
/// `describe(service:operation:)` from the tool list's AWS tools.
enum HSRAWSDiscovery {
  /// The encoded answer to `tools.awsServices`, `tools.awsOperations` or `tools.awsDescribe`.
  static func answer(_ operation: String, _ arguments: [String]) throws -> Data {
    let tools = HSRToolList.awsTools
    if let problem = HSRToolList.awsToolsProblem { throw HSRAWSDiscoveryError.toolsUnavailable(problem) }
    switch operation {
    case "tools.awsServices":
      var services: [String: AWSServiceInfo] = [:]
      for tool in tools {
        services[tool.service, default: AWSServiceInfo(
          name: tool.service, module: tool.module, modelName: tool.modelName, cliName: tool.cliService, toolCount: 0)].toolCount += 1
      }
      return try JSONEncoder().encode(services.values.sorted { $0.name < $1.name })
    case "tools.awsOperations":
      let service = try matching(arguments.first, tools)
      return try JSONEncoder().encode(tools.filter { $0.service == service }.map(info))
    case "tools.awsDescribe":
      let service = try matching(arguments.first, tools)
      let wanted = arguments.count > 1 ? arguments[1] : ""
      guard let tool = tools.first(where: {
        $0.service == service
          && ($0.name == "\(service).\(wanted)" || $0.operation == wanted || $0.cliOperation == wanted || $0.name == wanted)
      }) else { throw HSRAWSDiscoveryError.unknownOperation(service, wanted) }
      return try JSONEncoder().encode(info(tool))
    default:
      throw HSRCapabilityError.unsupportedOperation(plugin: "HSR", operation: operation)
    }
  }

  /// The Swift type of the service `name` names by its type, model or CLI name.
  private static func matching(_ name: String?, _ tools: [AWSToolEntry]) throws -> String {
    let wanted = (name ?? "").lowercased()
    guard let tool = tools.first(where: {
      $0.service.lowercased() == wanted || $0.modelName == wanted || $0.cliService == wanted || $0.module.lowercased() == wanted
    }) else { throw HSRAWSDiscoveryError.unknownService(name ?? "") }
    return tool.service
  }

  private static func info(_ tool: AWSToolEntry) -> AWSOperationInfo {
    AWSOperationInfo(
      name: tool.name, operation: tool.operation, header: tool.header, description: tool.description,
      isDestructive: tool.isDestructive)
  }
}

/// Why AWS discovery could not answer.
enum HSRAWSDiscoveryError: Error, Equatable, Sendable, LocalizedError {
  case toolsUnavailable(String)
  case unknownService(String)
  case unknownOperation(String, String)

  var errorDescription: String? {
    switch self {
    case .toolsUnavailable(let problem): "The AWS tools are unavailable: \(problem)"
    case .unknownService(let name): "No AWS service is called \(name); HSRAWS.services() lists them."
    case .unknownOperation(let service, let name): "\(service) has no operation \(name); HSRAWS.operations(service: \"\(service)\") lists them."
    }
  }
}
#endif
