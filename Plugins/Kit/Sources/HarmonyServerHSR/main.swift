import Foundation
import HarmonyHSR

HarmonyHSRPlugin.run { request in
  let input = try JSONDecoder().decode(HSRHarmonyServerRequest.self, from: request.payload)
  let invocation = try HarmonyServerInvocation.make(operation: request.operation, request: input)
  let result = try HSRProcess.run(
    "harmony", invocation.arguments, input: invocation.input, timeoutSeconds: invocation.timeoutSeconds)
  return try JSONEncoder().encode(result)
}

private struct HarmonyServerInvocation {
  var arguments: [String]
  var input: Data?
  var timeoutSeconds: Int64

  static func make(operation: String, request: HSRHarmonyServerRequest) throws -> Self {
    var arguments: [String]
    var input: Data?
    let timeoutSeconds: Int64

    switch operation {
    case "build":
      arguments = ["build"]
      if request.release == true { arguments.append("--release") }
      arguments += (request.targets ?? []).map(\.rawValue)
      input = nil
      timeoutSeconds = 1_800
    case "status":
      arguments = ["server", "status"]
      if request.json == true { arguments.append("--json") }
      input = nil
      timeoutSeconds = 60
    case "logs":
      arguments = ["server", "logs", "--since", request.since ?? "-10min", "--lines", String(request.lines ?? 200)]
      if let grep = request.grep { arguments += ["--grep", grep] }
      if request.json == true { arguments.append("--json") }
      input = nil
      timeoutSeconds = 60
    case "deploy":
      arguments = ["server", "deploy"]
      input = nil
      timeoutSeconds = 1_800
    case "restart", "stop", "start", "rollback":
      arguments = ["server", operation]
      input = nil
      timeoutSeconds = 600
    case "health":
      arguments = ["server", "health", "--since", request.since ?? "-10min"]
      if request.json == true { arguments.append("--json") }
      input = nil
      timeoutSeconds = 60
    case "usage":
      arguments = [
        "usage", "--since", request.since ?? "24h", "--by", request.by ?? "purpose", "--top", String(request.top ?? 10),
      ]
      if let conversation = request.conversation { arguments += ["--conversation", conversation] }
      if let purpose = request.purpose { arguments += ["--purpose", purpose] }
      if request.calls == true { arguments.append("--calls") }
      if request.json == true { arguments.append("--json") }
      input = nil
      timeoutSeconds = 120
    case "environmentNames":
      arguments = ["server", "env", "list"]
      if request.json == true { arguments.append("--json") }
      input = nil
      timeoutSeconds = 60
    case "setEnvironment":
      let name = try checkedEnvironmentName(request.name ?? "")
      guard let value = request.value else { throw HarmonyServerPluginError.missingEnvironmentValue }
      guard !value.contains(where: \.isNewline) else {
        throw HarmonyServerPluginError.environmentValueMustBeOneLine
      }
      arguments = ["server", "env", "set", name]
      input = Data((value + "\n").utf8)
      timeoutSeconds = 60
    case "unsetEnvironment":
      let name = try checkedEnvironmentName(request.name ?? "")
      arguments = ["server", "env", "unset", name]
      input = nil
      timeoutSeconds = 60
    default:
      throw HarmonyServerPluginError.unsupportedOperation(operation)
    }

    return Self(arguments: arguments, input: input, timeoutSeconds: timeoutSeconds)
  }

  private static func checkedEnvironmentName(_ name: String) throws -> String {
    guard !name.isEmpty, !name.contains("="), !name.contains(where: \.isWhitespace),
          !name.hasPrefix("#"), !name.utf8.contains(0)
    else { throw HarmonyServerPluginError.invalidEnvironmentName(name) }
    return name
  }
}

private enum HarmonyServerPluginError: Error, LocalizedError {
  case unsupportedOperation(String)
  case invalidEnvironmentName(String)
  case missingEnvironmentValue
  case environmentValueMustBeOneLine

  var errorDescription: String? {
    switch self {
    case .unsupportedOperation(let operation): "Unsupported harmony-server operation: \(operation)."
    case .invalidEnvironmentName(let name): "\(name) is not a valid environment variable name."
    case .missingEnvironmentValue: "server env set requires a value."
    case .environmentValueMustBeOneLine: "server env set accepts only a single-line value."
    }
  }
}