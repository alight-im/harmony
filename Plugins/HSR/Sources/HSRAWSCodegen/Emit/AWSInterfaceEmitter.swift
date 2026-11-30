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

  /// One operation's function: its required members, the files it streams
  /// and its confirmation as parameters, then its input as one request
  /// whose other members and settings are set in any order
  /// (PLUGIN_ARCHITECTURE.md, Order-free calls):
  /// `Lightsail.instances(Lightsail.GetInstancesRequest().region("us-east-1"))`.
  private func function(_ operation: AWSPlannedOperation) -> HSRScriptInterface.Function {
    var parameters: [HSRScriptInterface.Parameter] = []
    var assignments: [(field: String, value: String)] = []
    var usedNames: Set<String> = ["request", "machine", "source", "destination", "confirmed"]
    let fields = inputFields(operation.inputType)
    for parameter in operation.parameters where !parameter.member.isOptional && parameter.defaultValue == nil {
      let name = parameterName(parameter.member, used: &usedNames)
      parameters.append(.init(label: parameter.isUnlabeled ? "_" : nil, name: name, type: parameter.member.type.code))
      assignments.append((identifier(parameter.member.swiftName), name))
    }
    if let argument = operation.uploadArgument {
      parameters.append(.init(label: "from", name: "source", type: "String"))
      assignments.append((settingField(.upload, fields), "source"))
      assignments.append((settingField(.uploadArgument, fields), literal(argument)))
    }
    if operation.downloads {
      parameters.append(.init(label: "to", name: "destination", type: "String"))
      assignments.append((settingField(.download, fields), "destination"))
    }
    if operation.isDestructive {
      parameters.append(.init(name: "confirmed", type: "Bool"))
      assignments.append((settingField(.confirmed, fields), "confirmed"))
    }
    parameters += requestParameters(operation)
    var description = oneLine(operation.documentation ?? "Calls the `\(operation.awsName)` operation.")
    description += " (`aws \(plan.cliName) \(operation.cliName)`"
    if isPaginated(operation) { description += ", every page merged, at most the request's `maxItems` items when set" }
    description += ".)"
    if operation.isDestructive { description = "Destructive: pass `confirmed: true` only after the person agreed. " + description }
    if operation.isDeprecated { description += " Deprecated by AWS." }
    return HSRScriptInterface.Function(
      namespace: plan.typeName, name: identifier(operation.functionName), group: plan.typeName, parameters: parameters,
      returns: operation.outputType.map { "\(plan.typeName).\($0)" }, description: description, plugin: "aws",
      operation: "\(plan.cliName) \(operation.cliName)", request: request(assignments), machine: "machine")
  }

  private func function(_ waiter: AWSPlannedWaiter) -> HSRScriptInterface.Function {
    var parameters: [HSRScriptInterface.Parameter] = []
    var assignments: [(field: String, value: String)] = []
    var usedNames: Set<String> = ["request", "machine"]
    for parameter in waiter.operation.parameters where !parameter.member.isOptional && parameter.defaultValue == nil {
      let name = parameterName(parameter.member, used: &usedNames)
      parameters.append(.init(name: name, type: parameter.member.type.code))
      assignments.append((identifier(parameter.member.swiftName), name))
    }
    assignments.append((settingField(.timeoutSeconds, inputFields(waiter.operation.inputType)), String(waiter.timeoutSeconds)))
    parameters += requestParameters(waiter.operation)
    return HSRScriptInterface.Function(
      namespace: plan.typeName, name: waiter.functionName, group: plan.typeName, parameters: parameters, returns: nil,
      description: oneLine(waiter.documentation)
        + " (`aws \(plan.cliName) wait \(waiter.cliName)`, for at most \(waiter.timeoutSeconds) seconds.)",
      plugin: "aws", operation: "\(plan.cliName) wait \(waiter.cliName)", request: request(assignments),
      machine: "machine")
  }

  /// The request and machine every function ends with: the operation's input
  /// type, or ``AWSCallSettings/type`` when it takes none.
  private func requestParameters(_ operation: AWSPlannedOperation) -> [HSRScriptInterface.Parameter] {
    [
      .init(label: "_", name: "request", type: requestType(operation), defaultValue: ".init()"),
      .init(label: "on", name: "machine", type: "String?", defaultValue: "nil"),
    ]
  }

  private func requestType(_ operation: AWSPlannedOperation) -> String {
    operation.inputType.map { "\(plan.typeName).\($0)" } ?? AWSCallSettings.type
  }

  /// The request expression: the request with the function's parameters
  /// set by its modifiers, `request.instanceIDs(instanceIDs).hsrConfirmed(confirmed)`.
  private func request(_ assignments: [(field: String, value: String)]) -> String {
    "request" + assignments.map { ".\($0.field)(\($0.value))" }.joined()
  }

  /// The Swift names of an input type's own members; none without input.
  private func inputFields(_ inputType: String?) -> Set<String> {
    guard let inputType, let input = plan.types.first(where: { $0.name == inputType }),
      case .structure(let members) = input.kind
    else { return [] }
    return Set(members.map { identifier($0.swiftName) })
  }

  /// The field a setting has in an input type whose own members are
  /// `members`: ``AWSCallSettings/field``, or its `hsr`-prefixed name when an
  /// AWS member already has that name, which it keeps.
  private func settingField(_ setting: AWSCallSettings, _ members: Set<String>) -> String {
    members.contains(setting.field) ? setting.prefixedField : setting.field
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
      let users = plan.operations.filter { $0.inputType == type.name }
      let waiters = plan.waiters.filter { $0.operation.inputType == type.name }
      // An input is a request (PLUGIN_ARCHITECTURE.md, Order-free calls):
      // every member defaulted, set in any order; a type that holds itself
      // stays a plain structure, since a request's fields are never boxed.
      guard !users.isEmpty || !waiters.isEmpty, !members.contains(where: { $0.storage == .indirect }) else {
        return .init(name: name, group: plan.typeName, kind: .structure(members.map { member in
          HSRScriptInterface.Field(
            name: identifier(member.swiftName), type: storedType(member), key: member.wireName,
            isIndirect: member.storage == .indirect)
        }))
      }
      let defaults = Dictionary(
        (users + waiters.map(\.operation)).flatMap(\.parameters).compactMap { parameter in
          parameter.defaultValue.map { (parameter.member.wireName, $0) }
        }, uniquingKeysWith: { first, _ in first })
      var fields = members.map { member -> HSRScriptInterface.Field in
        if let value = defaults[member.wireName] {
          return .init(name: identifier(member.swiftName), type: member.type.code, key: member.wireName, defaultValue: value)
        }
        // A required member the function takes as a parameter still starts nil.
        return .init(name: identifier(member.swiftName), type: member.type.code + "?", key: member.wireName, defaultValue: "nil")
      }
      let own = Set(fields.map(\.name))
      var settings: [AWSCallSettings] = [.region, .profile]
      if users.contains(where: isPaginated) { settings.append(.maxItems) }
      if users.contains(where: \.isDestructive) { settings.append(.confirmed) }
      if users.contains(where: \.downloads) { settings.append(.download) }
      if users.contains(where: { $0.uploadArgument != nil }) { settings += [.upload, .uploadArgument] }
      if !waiters.isEmpty { settings.append(.timeoutSeconds) }
      fields += settings.map { setting in
        .init(
          name: settingField(setting, own), type: setting.swiftType + "?", key: setting.key, defaultValue: "nil",
          description: setting.summary)
      }
      return .init(name: name, group: plan.typeName, kind: .request(fields))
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

  /// Parameter names must also be unique after avoiding generated arguments.
  private func parameterName(_ member: AWSPlannedMember, used: inout Set<String>) -> String {
    var name = AWSNaming.bare(identifier(member: member))
    while !used.insert(name).inserted { name += "Value" }
    return identifier(name)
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
