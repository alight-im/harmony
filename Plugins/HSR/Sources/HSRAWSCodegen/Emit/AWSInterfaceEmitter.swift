import HSRAWSCatalog
import HSRAppPackage

/// Writes a service's part of the AWS App's script interface from its plan
/// (PLUGIN_ARCHITECTURE.md, Harmony's Apps, AWS): the service as a group,
/// one function per operation and waiter, each a single call to the AWS
/// App's plugin, and the service's shapes as data types. The generator knows
/// every function and type already, so it writes the interface as data:
/// nothing parses Swift to find them again.
///
/// Every request is the operation's input in AWS's own member names, so the
/// plugin hands it to `aws --cli-input-json` unchanged, with the call's
/// settings under keys starting `hsr.` (``AWSCallSettings``), which the
/// plugin takes out first.
struct AWSInterfaceEmitter {
  let plan: AWSServicePlan

  /// The service's group, functions and types.
  func part() -> (group: HSRScriptInterface.Group, functions: [HSRScriptInterface.Function], types: [HSRScriptInterface.DataType]) {
    let group = HSRScriptInterface.Group(name: plan.typeName, summary: "\(oneLine(plan.fullName)), through `aws \(plan.cliName)`.")
    let functions = plan.operations.map(function) + plan.waiters.map(function)
    return (group, functions, plan.types.map(dataType))
  }

  // MARK: - Functions

  private func function(_ operation: AWSPlannedOperation) -> HSRScriptInterface.Function {
    var parameters = parameterList(operation)
    var settings: [AWSCallSettings: String] = [.region: "region", .profile: "profile"]
    if let argument = operation.uploadArgument {
      settings[.upload] = "source"
      settings[.uploadArgument] = literal(argument)
    }
    if operation.downloads { settings[.download] = "destination" }
    if operation.isDestructive { settings[.confirmed] = "confirmed" }
    if isPaginated(operation) {
      parameters.append(.init(name: "maxItems", type: "Int?", defaultValue: "nil"))
      settings[.maxItems] = "maxItems"
    }
    parameters += Self.context
    var description = oneLine(operation.documentation ?? "Calls the `\(operation.awsName)` operation.")
    description += " (`aws \(plan.cliName) \(operation.cliName)`"
    if isPaginated(operation) { description += ", every page merged, at most `maxItems` items when given" }
    description += ".)"
    if operation.isDestructive { description = "Destructive: pass `confirmed: true` only after the person agreed. " + description }
    if operation.isDeprecated { description += " Deprecated by AWS." }
    return HSRScriptInterface.Function(
      namespace: plan.typeName, name: identifier(operation.functionName), group: plan.typeName, parameters: parameters,
      returns: operation.outputType.map { "\(plan.typeName).\($0)" }, description: description, plugin: "aws",
      operation: "\(plan.cliName) \(operation.cliName)", request: request(operation, settings: settings), machine: "machine")
  }

  private func function(_ waiter: AWSPlannedWaiter) -> HSRScriptInterface.Function {
    let parameters = waiter.operation.parameters.map { parameter in
      HSRScriptInterface.Parameter(
        name: identifier(member: parameter.member),
        type: parameter.member.type.code + (parameter.member.isOptional ? "?" : ""),
        defaultValue: parameter.member.isOptional ? "nil" : nil)
    } + Self.context
    let settings: [AWSCallSettings: String] = [
      .timeoutSeconds: String(waiter.timeoutSeconds), .region: "region", .profile: "profile",
    ]
    return HSRScriptInterface.Function(
      namespace: plan.typeName, name: waiter.functionName, group: plan.typeName, parameters: parameters, returns: nil,
      description: oneLine(waiter.documentation)
        + " (`aws \(plan.cliName) wait \(waiter.cliName)`, for at most \(waiter.timeoutSeconds) seconds.)",
      plugin: "aws", operation: "\(plan.cliName) wait \(waiter.cliName)",
      request: request(waiter.operation, settings: settings), machine: "machine")
  }

  /// Where and as whom every call runs.
  private static let context: [HSRScriptInterface.Parameter] = [
    .init(name: "region", type: "String?", defaultValue: "nil"),
    .init(name: "profile", type: "String?", defaultValue: "nil"),
    .init(label: "on", name: "machine", type: "String?", defaultValue: "nil"),
  ]

  /// The request expression: the input type built from the parameters in
  /// its fields' order, then the settings in theirs (``AWSCallSettings``'s
  /// cases, the order the input types declare them); ``AWSCallSettings/type``
  /// when the operation takes no input.
  private func request(_ operation: AWSPlannedOperation, settings given: [AWSCallSettings: String]) -> String {
    let settings = AWSCallSettings.allCases.compactMap { setting in given[setting].map { "\(setting.field): \($0)" } }
    guard let inputType = operation.inputType,
      let input = plan.types.first(where: { $0.name == inputType }), case .structure(let members) = input.kind
    else { return "\(AWSCallSettings.type)(\(settings.joined(separator: ", ")))" }
    let parameters = Set(operation.parameters.map(\.member.wireName))
    let values = members.filter { parameters.contains($0.wireName) }.map { member in
      "\(identifier(member.swiftName)): \(identifier(member: member))"
    }
    return "\(plan.typeName).\(inputType)(\((values + settings).joined(separator: ", ")))"
  }

  /// The parameters of a function calling `operation`: required members,
  /// the files it streams, optional members, then its confirmation.
  private func parameterList(_ operation: AWSPlannedOperation) -> [HSRScriptInterface.Parameter] {
    var required: [HSRScriptInterface.Parameter] = []
    var optional: [HSRScriptInterface.Parameter] = []
    for parameter in operation.parameters {
      let name = identifier(member: parameter.member)
      let label = parameter.isUnlabeled ? "_" : nil
      let type = parameter.member.type.code
      if parameter.member.isOptional {
        optional.append(.init(label: label, name: name, type: type + "?", defaultValue: "nil"))
      } else if let value = parameter.defaultValue {
        optional.append(.init(label: label, name: name, type: type, defaultValue: value))
      } else {
        required.append(.init(label: label, name: name, type: type))
      }
    }
    if operation.uploadArgument != nil { required.append(.init(label: "from", name: "source", type: "String")) }
    if operation.downloads { required.append(.init(label: "to", name: "destination", type: "String")) }
    var all = required + optional
    if operation.isDestructive { all.append(.init(name: "confirmed", type: "Bool")) }
    return all
  }

  private func isPaginated(_ operation: AWSPlannedOperation) -> Bool {
    switch operation.result {
    case .paginatedItems, .paginatedPages: true
    default: false
    }
  }

  // MARK: - Types

  /// A data type: fields and cases only, without AWS's documentation of
  /// them (the model reads functions' descriptions, never fields').
  private func dataType(_ type: AWSPlannedType) -> HSRScriptInterface.DataType {
    let name = "\(plan.typeName).\(type.name)"
    switch type.kind {
    case .identifier:
      return .init(name: name, group: plan.typeName, kind: .stringValue([]))
    case .enumeration(let cases):
      return .init(
        name: name, group: plan.typeName,
        kind: .stringValue(cases.map { .init(name: identifier($0.name), rawValue: literal($0.rawValue)) }))
    case .structure(let members):
      var fields = members.map { member in
        HSRScriptInterface.Field(
          name: identifier(member.swiftName), type: storedType(member), key: member.wireName,
          isIndirect: member.storage == .indirect)
      }
      let isInput = plan.operations.contains { $0.inputType == type.name }
        || plan.waiters.contains { $0.operation.inputType == type.name }
      if isInput {
        fields += AWSCallSettings.allCases.map { .init(name: $0.field, type: $0.swiftType + "?", key: $0.key) }
      }
      return .init(name: name, group: plan.typeName, kind: .structure(fields))
    case .union(let members):
      return .init(
        name: name, group: plan.typeName,
        kind: .union(members.map { .init(name: caseName($0), type: $0.type.code, key: $0.wireName) }))
    }
  }

  /// A union member's case: `unknown` is the generated module's own.
  private func caseName(_ member: AWSPlannedMember) -> String {
    identifier(member.swiftName == "unknown" ? "unknownValue" : member.swiftName)
  }

  /// Indirect members are always optional: the box reads a missing key as nil.
  private func storedType(_ member: AWSPlannedMember) -> String {
    member.type.code + (member.isOptional || member.storage == .indirect ? "?" : "")
  }

  // MARK: - Helpers

  private func identifier(_ name: String) -> String { AWSNaming.identifier(name) }

  /// A member's parameter name: the functions' own parameters keep theirs.
  private func identifier(member: AWSPlannedMember) -> String {
    let name = member.swiftName
    let reserved = ["confirmed", "source", "destination", "region", "profile", "machine", "maxItems"]
    return identifier(reserved.contains(name) ? name + "Value" : name)
  }

  private func oneLine(_ text: String) -> String {
    String(text.unicodeScalars.map { $0.value < 0x20 ? " " : Character($0) })
  }

  /// `value` as a Swift string literal.
  func literal(_ value: String) -> String {
    var out = "\""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\\": out += "\\\\"
      case "\"": out += "\\\""
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      default:
        if scalar.value < 0x20 { out += "\\u{\(String(scalar.value, radix: 16))}" } else { out.unicodeScalars.append(scalar) }
      }
    }
    return out + "\""
  }
}
