import HSRAWSCatalog

/// Decides the Swift API of one AWS service from its models: names in the
/// Swift API Design Guidelines' style, Swift types for AWS's shapes, a
/// function for every operation the CLI runs (pagination hidden behind
/// `AWSPaginated`), handles for its resources and its waiters.
struct AWSServicePlanner {
  private let models: AWSServiceModels
  private let override: AWSServiceOverride
  private let graph: AWSShapeGraph
  private var service: BotocoreService { models.service }

  /// Shape → generated type name.
  private var typeNames: [String: String] = [:]
  private var usedTypeNames: Set<String> = []
  /// Member name (`InstanceId`) → identifier type (`InstanceID`).
  private var identifierMembers: [String: String] = [:]
  /// Resource shape (`Instance`) → identifier type.
  private var identifierResources: [String: String] = [:]
  /// Shapes that need a generated type, and whether it is public.
  private var needed: [String: Bool] = [:]

  /// Names a generated type may not take: they would hide the Swift,
  /// Foundation, HarmonyHSR or HSRAWS types the generated API uses.
  static let reservedTypeNames: Set<String> = [
    "String", "Int", "Int64", "Double", "Bool", "Date", "Data", "Error", "Optional", "Array", "Dictionary", "Set",
    "Result", "Type", "Protocol", "Self", "Any", "Codable", "Sendable", "Decoder", "Encoder", "URL", "Character",
    "Never", "Void", "Float", "CodingKey", "CodingKeys", "Equatable", "Hashable", "AWSDocument", "AWSContext",
    "AWSPaginated", "AWSError", "AWSIndirect", "AWSTagList", "AWSFilterList", "AWSStringValue", "AWSUnionKey",
    "AWSNoInput", "AWSNoOutput", "AWSKeyValueSpelling", "HSRAWS", "AWSCallOptions", "HSRIndirect",
    "HSRNoAnswer", "HSRCodingKey", "HSRToolGroup", "HSRRemoteCall",
  ]

  init(_ models: AWSServiceModels) {
    self.models = models
    override = AWSOverrides.override(for: models.name)
    let outputs = models.service.operations.values.compactMap(\.output?.shape)
    graph = AWSShapeGraph(models.service, outputs: outputs)
  }

  /// The service's plan.
  mutating func plan() -> AWSServicePlan {
    let typeName = Self.serviceTypeName(models)
    usedTypeNames = Self.reservedTypeNames.union([typeName])
    findIdentifiers()
    var operations = service.operations.keys.sorted().compactMap { name -> AWSPlannedOperation? in
      guard let cli = models.cli.operations[name], let operation = service.operations[name] else { return nil }
      return planOperation(operation, cliName: cli)
    }
    nameOperations(&operations)
    let waiters = planWaiters(operations)
    let resources = planResources(operations, waiters: waiters, serviceType: typeName)
    var types: [AWSPlannedType] = identifierResources.keys.sorted().compactMap { shape in
      identifierResources[shape].map {
        AWSPlannedType(
          name: $0, kind: .identifier,
          documentation: "Identifies one \(AWSNaming.words(shape).joined(separator: " ").lowercased()).", isPublic: true)
      }
    }
    var emitted: Set<String> = []
    var planned: [(shape: String, type: AWSPlannedType)] = []
    while let shape = needed.keys.filter({ !emitted.contains($0) }).sorted().first {
      emitted.insert(shape)
      if let type = planType(shape) { planned.append((shape, type)) }
    }
    // A type planned early may be referenced by a public one planned later:
    // access is decided once every reference is known.
    for var entry in planned {
      if case .structure = entry.type.kind { entry.type.isPublic = needed[entry.shape] ?? false }
      types.append(entry.type)
    }
    return AWSServicePlan(
      modelName: models.name, cliName: models.cli.service, typeName: typeName,
      fullName: service.metadata.serviceFullName ?? typeName, types: types, operations: operations,
      resources: resources, waiters: waiters)
  }

  /// `EC2`, `S3`, `CloudWatchLogs`: the service's id as one type name.
  static func serviceTypeName(_ models: AWSServiceModels) -> String {
    var name = AWSNaming.upperCamel(AWSNaming.words(models.service.metadata.serviceId ?? models.name))
    if name.first?.isNumber ?? true { name = "AWS" + name }
    if reservedTypeNames.contains(name) { name += "Service" }
    return name
  }

  // MARK: - Types

  /// Structures `R` with an `RId` member make `RID`, the identifier members
  /// `RId` and `RIds` of every structure are typed with.
  private mutating func findIdentifiers() {
    let io = Set(service.operations.values.flatMap { [$0.input?.shape, $0.output?.shape].compactMap { $0 } })
    for (name, shape) in service.shapes.sorted(by: { $0.key < $1.key })
    where shape.type == "structure" && shape.exception != true && !io.contains(name) {
      guard let member = shape.members?["\(name)Id"], let target = service.shapes[member.shape],
        target.type == "string", target.enum == nil
      else { continue }
      let typeName = uniqueTypeName(AWSNaming.upperCamel(AWSNaming.words(name)) + "ID")
      identifierResources[name] = typeName
      identifierMembers["\(name)Id"] = typeName
    }
  }

  private mutating func uniqueTypeName(_ proposed: String) -> String {
    var name = proposed
    if Self.reservedTypeNames.contains(name) || usedTypeNames.contains(name) { name += "Info" }
    var counter = 2
    while usedTypeNames.contains(name) {
      name = proposed + "\(counter)"
      counter += 1
    }
    usedTypeNames.insert(name)
    return name
  }

  /// The generated type name of a shape, marking it needed.
  private mutating func typeName(_ shape: String, isPublic: Bool) -> String {
    needed[shape] = (needed[shape] ?? false) || isPublic
    if let name = typeNames[shape] { return name }
    let name = uniqueTypeName(AWSNaming.upperCamel(AWSNaming.words(shape)))
    typeNames[shape] = name
    return name
  }

  /// The Swift type of a member, or of a shape when `member` is nil.
  /// `special` turns tag and filter lists into dictionaries.
  private mutating func swiftType(_ shapeName: String, member: String?, special: Bool = true) -> AWSSwiftType? {
    guard let shape = service.shapes[shapeName] else { return nil }
    if let member, let identifier = identifierMembers[member], shape.type == "string", shape.enum == nil {
      return .named(identifier)
    }
    switch shape.type {
    case "string":
      return shape.enum == nil ? .string : .named(typeName(shapeName, isPublic: true))
    case "integer": return .int
    case "long": return .int64
    case "float", "double": return .double
    case "boolean": return .bool
    case "timestamp": return .date
    case "blob": return .data
    case "structure":
      // A document is open JSON of AWS's with no Swift type: like a
      // stream, it is left out, and `HSRAWS.call` passes it as JSON text.
      if shape.document == true { return nil }
      if shape.exception == true || shape.eventstream == true { return nil }
      return .named(typeName(shapeName, isPublic: true))
    case "list":
      guard let element = shape.member else { return nil }
      if special, let spelling = graph.tagSpelling(element.shape) { return .tags(spelling) }
      if special, graph.isFilter(element.shape) { return .filters }
      let elementMember = member.flatMap { $0.hasSuffix("Ids") ? String($0.dropLast()) : nil }
      return swiftType(element.shape, member: elementMember, special: special).map { .list($0) }
    case "map":
      guard let value = shape.value else { return nil }
      return swiftType(value.shape, member: nil, special: special).map { .map($0) }
    default:
      return nil
    }
  }

  /// The members of a structure or union, in Swift.
  private mutating func members(of shapeName: String, special: Bool, dropping dropped: Set<String> = []) -> [AWSPlannedMember] {
    guard let shape = service.shapes[shapeName] else { return [] }
    let required = Set(shape.required ?? [])
    let optionalEverywhere = graph.outputReachable.contains(shapeName)
    var used: Set<String> = []
    var result: [AWSPlannedMember] = []
    let names = (shape.members ?? [:]).keys.sorted { (required.contains($0) ? 0 : 1, $0) < (required.contains($1) ? 0 : 1, $1) }
    for wire in names where !dropped.contains(wire) {
      guard let reference = shape.members?[wire], service.shapes[reference.shape]?.streaming != true,
        reference.streaming != true,
        let type = swiftType(reference.shape, member: wire, special: special)
      else { continue }
      var name = AWSNaming.bare(AWSNaming.identifier(AWSNaming.lowerCamel(AWSNaming.words(wire))))
      if name == "self" || name.isEmpty { name += "Value" }
      while used.contains(name) { name += "Value" }
      used.insert(name)
      result.append(
        AWSPlannedMember(
          swiftName: name, wireName: wire, type: type,
          isOptional: optionalEverywhere || !required.contains(wire),
          storage: graph.indirectMembers.contains("\(shapeName).\(wire)") ? .indirect : .plain,
          documentation: AWSDocumentation.summary(reference.documentation, limit: 160)))
    }
    return result
  }

  private mutating func planType(_ shapeName: String) -> AWSPlannedType? {
    guard let shape = service.shapes[shapeName], let name = typeNames[shapeName] else { return nil }
    let documentation = AWSDocumentation.summary(shape.documentation, limit: 300)
    let isPublic = needed[shapeName] ?? false
    if let values = shape.enum {
      var used: Set<String> = []
      let cases = values.enumerated().map { index, value -> (name: String, rawValue: String) in
        var caseName = AWSNaming.bare(AWSNaming.identifier(AWSNaming.lowerCamel(AWSNaming.words(value))))
        if caseName.isEmpty || caseName == "value" { caseName = "value\(index)" }
        if caseName == "self" || caseName == "init" || caseName == "rawValue" || caseName == "description" { caseName += "Value" }
        while used.contains(caseName) { caseName += "_" }
        used.insert(caseName)
        return (caseName, value)
      }
      return AWSPlannedType(name: name, kind: .enumeration(cases), documentation: documentation, isPublic: true)
    }
    if shape.union == true {
      return AWSPlannedType(
        name: name, kind: .union(members(of: shapeName, special: false)), documentation: documentation, isPublic: true)
    }
    return AWSPlannedType(
      name: name, kind: .structure(members(of: shapeName, special: false)), documentation: documentation,
      isPublic: isPublic)
  }

  // MARK: - Operations

  private mutating func planOperation(_ operation: BotocoreService.Operation, cliName: String) -> AWSPlannedOperation {
    let paginator = models.paginators?.pagination[operation.name]
    var hidden: Set<String> = []
    var pagination: AWSPlannedOperation.Pagination?
    var result: AWSPlannedOperation.Result = .void
    var outputType: String?
    var downloads = false
    var uploadArgument: String?

    if let outputShape = operation.output?.shape, let shape = service.shapes[outputShape] {
      let members = shape.members ?? [:]
      downloads = members.values.contains { service.shapes[$0.shape]?.streaming == true || $0.streaming == true }
      let readable = members.filter { service.shapes[$0.value.shape]?.streaming != true && $0.value.streaming != true }
      if let paginator, let planned = planPagination(
        paginator, resultKey: override.resultKeys[operation.name], input: operation.input?.shape, output: outputShape)
      {
        pagination = planned.pagination
        hidden = planned.hidden
        outputType = typeName(outputShape, isPublic: planned.publicPage)
        result = planned.result(outputType ?? "")
      } else if readable.count == 1, let (wire, reference) = readable.first,
        let type = swiftType(reference.shape, member: wire)
      {
        outputType = typeName(outputShape, isPublic: false)
        result = .member(memberSwiftName(outputShape, wire), type)
      } else if !readable.isEmpty {
        outputType = typeName(outputShape, isPublic: true)
        result = .output(outputType ?? "")
      }
    }

    var parameters: [AWSPlannedParameter] = []
    var inputType: String?
    if let inputShape = operation.input?.shape, let shape = service.shapes[inputShape] {
      for (wire, reference) in shape.members ?? [:]
      where service.shapes[reference.shape]?.streaming == true || reference.streaming == true {
        hidden.insert(wire)
        uploadArgument = "--" + Self.kebab(wire)
      }
      inputType = typeName(inputShape, isPublic: false)
      let all = members(of: inputShape, special: false)
      let visible = all.filter { !hidden.contains($0.wireName) }
      let words = Set(cliName.split(separator: "-").map(String.init))
      let defaults = override.defaults[operation.name] ?? [:]
      parameters = visible.map { member in
        AWSPlannedParameter(
          member: member,
          isUnlabeled: visible.count(where: { !$0.isOptional }) == 1 && !member.isOptional
            && Self.namesOperation(member.wireName, words: words),
          defaultValue: defaults[member.wireName])
      }
    }

    return AWSPlannedOperation(
      awsName: operation.name, cliName: cliName, functionName: "", verbStripped: false,
      documentation: AWSDocumentation.summary(operation.documentation, limit: 500), parameters: parameters,
      inputType: inputType, outputType: outputType, result: result, pagination: pagination,
      isDestructive: AWSOperationSafety.isDestructive(cliOperation: cliName),
      isDeprecated: operation.deprecated == true, downloads: downloads, uploadArgument: uploadArgument)
  }

  /// Whether a member's words (without `Id`, `Name`, `Arn`…) are the
  /// operation's, so its value needs no label: `stopInstances(_ ids:)`.
  private static func namesOperation(_ wire: String, words: Set<String>) -> Bool {
    var memberWords = AWSNaming.words(wire).map { $0.lowercased() }
    let suffixes: Set<String> = ["id", "ids", "name", "names", "arn", "arns", "identifier", "identifiers", "url"]
    if memberWords.count > 1, let last = memberWords.last, suffixes.contains(last) { memberWords.removeLast() }
    return !memberWords.isEmpty && memberWords.allSatisfy { word in
      words.contains(word) || words.contains(word + "s") || words.contains(word + "es")
        || (word.hasSuffix("s") && words.contains(String(word.dropLast())))
    }
  }

  private mutating func memberSwiftName(_ shape: String, _ wire: String) -> String {
    members(of: shape, special: false).first { $0.wireName == wire }?.swiftName
      ?? AWSNaming.lowerCamel(AWSNaming.words(wire))
  }

  /// `InstanceIds` → `instance-ids`, the CLI's spelling of a member's option.
  static func kebab(_ wire: String) -> String {
    AWSNaming.words(wire).map { $0.lowercased() }.joined(separator: "-")
  }

  private struct PlannedPagination {
    var pagination: AWSPlannedOperation.Pagination
    var hidden: Set<String>
    var publicPage: Bool
    var result: (String) -> AWSPlannedOperation.Result
  }

  /// Pagination the generated code drives itself: one string token in and
  /// out (`A` or `A.B`), and a result read from the page.
  private mutating func planPagination(
    _ paginator: BotocorePaginators.Paginator, resultKey: String?, input: String?, output: String
  ) -> PlannedPagination? {
    guard paginator.inputToken.count == 1, paginator.outputToken.count == 1, let input,
      let inputShape = service.shapes[input], let tokenMember = inputShape.members?[paginator.inputToken[0]],
      service.shapes[tokenMember.shape]?.type == "string"
    else { return nil }
    guard let token = memberPath(paginator.outputToken[0], in: output, expecting: "string") else { return nil }
    var hidden: Set<String> = [paginator.inputToken[0]]
    if let limit = paginator.limitKey, !(inputShape.required ?? []).contains(limit) { hidden.insert(limit) }
    var next = token
    if let more = paginator.moreResults {
      guard let flag = memberPath(more, in: output, expecting: "boolean") else { return nil }
      next = "\(flag) == true ? \(token) : nil"
    }
    let inputToken = memberSwiftName(input, paginator.inputToken[0])
    let pagination = AWSPlannedOperation.Pagination(inputToken: inputToken, nextToken: next)
    let keys = resultKey.map { [$0] } ?? paginator.resultKey
    if keys.count == 1, let items = itemsPath(keys[0], in: output) {
      return PlannedPagination(
        pagination: pagination, hidden: hidden, publicPage: false,
        result: { .paginatedItems(element: items.element, page: $0, items: items.expression) })
    }
    return PlannedPagination(pagination: pagination, hidden: hidden, publicPage: true, result: { .paginatedPages(page: $0) })
  }

  /// The Swift expression (on `$0`) reading `A` or `A.B` of a page, when
  /// every step is a structure member and the last has the type expected.
  private mutating func memberPath(_ path: String, in shapeName: String, expecting type: String) -> String? {
    let steps = path.split(separator: ".").map(String.init)
    guard (1...2).contains(steps.count) else { return nil }
    var shape = shapeName
    var expression = "$0"
    for (position, step) in steps.enumerated() {
      guard let member = service.shapes[shape]?.members?[step], let target = service.shapes[member.shape] else { return nil }
      expression += "?.\(memberSwiftName(shape, step))"
      if position == steps.count - 1 {
        guard target.type == type else { return nil }
      } else {
        guard target.type == "structure" else { return nil }
        shape = member.shape
      }
    }
    // The page itself is not optional: its first member is read with `.`.
    return expression.replacingOccurrences(of: "$0?.", with: "$0.", options: .anchored)
  }

  /// The items of a page: `Items` (a list member) or `A[].B` / `A[].B[]`
  /// (a list of structures, each with a list `B`), flattened.
  private mutating func itemsPath(_ key: String, in shapeName: String) -> (element: AWSSwiftType, expression: String)? {
    if key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) {
      guard let member = service.shapes[shapeName]?.members?[key], let type = swiftType(member.shape, member: key),
        case .list(let element) = type
      else { return nil }
      return (element, "$0.\(memberSwiftName(shapeName, key)) ?? []")
    }
    let parts = key.replacingOccurrences(of: "[]", with: "").split(separator: ".").map(String.init)
    guard parts.count == 2, key.hasPrefix(parts[0] + "[]."),
      let outer = service.shapes[shapeName]?.members?[parts[0]], let list = service.shapes[outer.shape],
      list.type == "list", let structure = list.member?.shape,
      let inner = service.shapes[structure]?.members?[parts[1]],
      let type = swiftType(inner.shape, member: parts[1]), case .list(let element) = type
    else { return nil }
    _ = typeName(structure, isPublic: true)
    let outerName = memberSwiftName(shapeName, parts[0])
    let innerName = memberSwiftName(structure, parts[1])
    return (element, "($0.\(outerName) ?? []).flatMap { $0.\(innerName) ?? [] }")
  }

  /// Gives every operation its Swift name: `describe-instances` →
  /// `instances`, `create-bucket` → `createBucket`. A `Describe`, `Get` or
  /// `List` is dropped unless the shorter name would collide, which keeps it.
  private func nameOperations(_ operations: inout [AWSPlannedOperation]) {
    let full = operations.map { AWSNaming.lowerCamel($0.cliName.split(separator: "-").map(String.init)) }
    var stripped = operations.map { operation -> String? in
      let words = operation.cliName.split(separator: "-").map(String.init)
      guard let verb = words.first, ["describe", "get", "list"].contains(verb), words.count > 1 else { return nil }
      return AWSNaming.lowerCamel(Array(words.dropFirst()))
    }
    let reserved: Set<String> = ["context", "cliName", "init", "wait", "region", "profile", "machine"]
    var counts: [String: Int] = [:]
    for name in stripped.compactMap({ $0 }) + full { counts[name, default: 0] += 1 }
    for index in stripped.indices {
      if let name = stripped[index], counts[name, default: 0] > 1 || reserved.contains(name) || AWSNaming.keywords.contains(name) {
        stripped[index] = nil
      }
    }
    for index in operations.indices {
      let overridden = override.operationNames[operations[index].awsName]
      let name = overridden ?? stripped[index] ?? full[index]
      operations[index].functionName = AWSNaming.keywords.contains(name) ? name + "Operation" : name
      operations[index].verbStripped = overridden == nil && stripped[index] != nil
    }
    // An override can collide with a generated name: the generated one keeps its verb.
    let overriddenNames = Set(operations.filter { override.operationNames[$0.awsName] != nil }.map(\.functionName))
    for index in operations.indices
    where override.operationNames[operations[index].awsName] == nil && overriddenNames.contains(operations[index].functionName) {
      operations[index].functionName = full[index] == operations[index].functionName ? full[index] + "Operation" : full[index]
      operations[index].verbStripped = false
    }
  }

  // MARK: - Waiters and resources

  private func planWaiters(_ operations: [AWSPlannedOperation]) -> [AWSPlannedWaiter] {
    guard let waiters = models.waiters?.waiters else { return [] }
    let byName = Dictionary(uniqueKeysWithValues: operations.map { ($0.awsName, $0) })
    return waiters.keys.sorted().compactMap { name in
      guard let waiter = waiters[name], let cli = models.cli.waiters[name], let operation = byName[waiter.operation]
      else { return nil }
      let condition = AWSNaming.words(name).joined(separator: " ").lowercased()
      return AWSPlannedWaiter(
        awsName: name, cliName: cli, functionName: "waitUntil" + AWSNaming.upperCamel(AWSNaming.words(name)),
        operation: operation, timeoutSeconds: waiter.delay * waiter.maxAttempts + 60,
        documentation: "Waits until \(condition): polls `\(operation.functionName)` every \(waiter.delay) s, at most \(waiter.maxAttempts) times, and throws if the condition fails or never comes.")
    }
  }

  private func planResources(
    _ operations: [AWSPlannedOperation], waiters: [AWSPlannedWaiter], serviceType: String
  ) -> [AWSPlannedResource] {
    var candidates: [(name: String, members: Set<String>, type: AWSSwiftType)] = identifierResources.keys.sorted().compactMap {
      guard let type = identifierResources[$0] else { return nil }
      return ($0, ["\($0)Id", "\($0)Ids"], .named(type))
    }
    for resource in override.resources where !candidates.contains(where: { $0.name == resource.name }) {
      candidates.append((resource.name, [resource.member], .string))
    }
    let functionNames = Set(operations.map(\.functionName))
    var accessors: Set<String> = []
    var resources: [AWSPlannedResource] = []
    for candidate in candidates {
      let resourceWords = AWSNaming.words(candidate.name).map { $0.lowercased() }
      var methods: [AWSPlannedResource.Method] = []
      var names: Set<String> = []
      for operation in operations {
        guard let parameter = operation.parameters.first(where: {
          candidate.members.contains($0.member.wireName) && !$0.member.isOptional
            && ($0.member.type == candidate.type || $0.member.type == .list(candidate.type))
        }) else { continue }
        var name = Self.handleMethodName(operation, without: resourceWords)
        if names.contains(name) { name = operation.functionName }
        guard !names.contains(name) else { continue }
        names.insert(name)
        let isList: Bool
        if case .list = parameter.member.type { isList = true } else { isList = false }
        methods.append(.init(name: name, operation: operation, identifier: parameter.member, identifierIsList: isList))
      }
      var conditions: [AWSPlannedResource.Condition] = []
      var conditionNames: Set<String> = []
      for waiter in waiters {
        guard let parameter = waiter.operation.parameters.first(where: { candidate.members.contains($0.member.wireName) }),
          waiter.operation.parameters.allSatisfy({
            $0.member.isOptional || $0.defaultValue != nil || $0.member.wireName == parameter.member.wireName
          }),
          parameter.member.type == candidate.type || parameter.member.type == .list(candidate.type)
        else { continue }
        var words = AWSNaming.words(waiter.awsName).map { $0.lowercased() }
        if words.starts(with: resourceWords), words.count > resourceWords.count { words.removeFirst(resourceWords.count) }
        var name = AWSNaming.lowerCamel(words)
        if AWSNaming.keywords.contains(name) || name.isEmpty { name += "Condition" }
        if conditionNames.contains(name) { name = AWSNaming.lowerCamel(AWSNaming.words(waiter.awsName)) }
        guard !conditionNames.contains(name) else { continue }
        conditionNames.insert(name)
        let isList: Bool
        if case .list = parameter.member.type { isList = true } else { isList = false }
        conditions.append(.init(name: name, waiter: waiter, identifier: parameter.member, identifierIsList: isList))
      }
      guard !methods.isEmpty || !conditions.isEmpty else { continue }
      let accessor = AWSNaming.lowerCamel(resourceWords)
      let usable = !functionNames.contains(accessor) && !accessors.contains(accessor) && !AWSNaming.keywords.contains(accessor)
      if usable { accessors.insert(accessor) }
      resources.append(
        AWSPlannedResource(
          name: AWSNaming.upperCamel(AWSNaming.words(candidate.name)), accessor: usable ? accessor : nil,
          identifierType: candidate.type, methods: methods, conditions: conditions))
    }
    return resources
  }

  /// An operation's name on a handle: its function name without the
  /// resource's words (`stopInstances` → `stop`, `putBucketPolicy` →
  /// `putPolicy`); its verb when nothing else is left (`delete`).
  static func handleMethodName(_ operation: AWSPlannedOperation, without resource: [String]) -> String {
    let verb = operation.cliName.split(separator: "-").first.map(String.init) ?? "perform"
    var words = AWSNaming.words(operation.functionName).map { $0.lowercased() }
    if let start = (0..<words.count).first(where: { start in
      start + resource.count <= words.count && zip(words[start...], resource).enumerated().allSatisfy { offset, pair in
        pair.0 == pair.1 || (offset == resource.count - 1 && (pair.0 == pair.1 + "s" || pair.0 == pair.1 + "es"))
      }
    }) {
      words.removeSubrange(start..<(start + resource.count))
    }
    if words.isEmpty { words = [verb] }
    let name = AWSNaming.lowerCamel(words)
    return AWSNaming.keywords.contains(name) || name == "service" || name == "id" || name == "name" ? name + "Resource" : name
  }
}
