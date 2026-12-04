import Foundation
import HSRAppPackage
import SwiftParser
import SwiftSyntax

/// Extracts an App's script interface from its declared script API
/// (PLUGIN_ARCHITECTURE.md, Script interfaces): the Swift files of the App
/// that say what scripts may call. `hsr-package --script-api` runs it.
///
/// The declared API is ordinary Swift, compiled into the App's own plugin
/// too, following these rules:
///
/// - The **module namespace** is the public type named like the module
///   (`public enum HSRCairn`); its public static functions, in it and its
///   extensions, are the App's ungrouped functions.
/// - A **group** is a public type conforming to `HSRToolGroup`
///   (`public enum EC2: HSRToolGroup`); its public static functions are the
///   group's, and its doc comment's first sentence is the group's summary.
/// - Each function's body is one call:
///   `HSRRemoteCall.call(plugin: "<app>", operation: "<operation>",
///   request: <expression>, on: <machine>, as: <Answer>.self)`, or a call
///   to a static helper of its namespace (or the module namespace) whose
///   body is that call with the operation, request and machine as its
///   parameters (`try call("push", HSRPackageRequest(...), on: machine)`).
///   The request expression may use only the function's parameters.
/// - Every other public structure or enumeration is a **data type**: its
///   stored properties (and `CodingKeys`), cases or raw values, and the
///   defaults of its public initializer's parameters. Harmony gives it a
///   memberwise initializer; methods and computed properties stay private
///   to the App. A structure conforming to `HSRRequest` is a **request**:
///   its stored properties all have initial values, and Harmony gives it
///   `init()` and a modifier per field instead (Order-free calls).
public struct ScriptInterfaceExtractor: Sendable {
  /// The App's id, which its calls name as their plugin.
  public let app: String
  /// The App's script module, such as `HSRCairn`.
  public let module: String

  public init(app: String, module: String) {
    self.app = app
    self.module = module
  }

  /// What extraction found: the interface, and declarations it left out
  /// that a publisher may want to know about.
  public struct Result: Sendable {
    public var interface: HSRScriptInterface
    public var warnings: [String]
  }

  /// Extracts the interface from Swift sources, each a file's text with
  /// its path for messages.
  ///
  /// - Throws: ``ScriptInterfaceExtractionError`` naming every declaration
  ///   that breaks the rules.
  public func extract(sources: [(path: String, text: String)]) throws -> Result {
    let collector = ScriptDeclarationCollector()
    for source in sources { collector.walk(Parser.parse(source: source.text)) }
    var problems: [String] = []
    var warnings: [String] = []

    let groupTypes = collector.order.filter { name in
      (collector.bodies[name] ?? []).contains { $0.inherited.contains("HSRToolGroup") }
    }
    for group in groupTypes where group.contains(".") {
      problems.append("\(group): a group must be a top-level type")
    }
    let namespaces = Set([module] + groupTypes)
    guard collector.bodies[module] != nil else {
      throw ScriptInterfaceExtractionError(problems: ["no public type is named \(module), the module namespace"])
    }

    var groups: [HSRScriptInterface.Group] = []
    for name in groupTypes {
      let summary = Self.firstSentence((collector.bodies[name] ?? []).map(\.documentation).first { !$0.isEmpty } ?? "")
      if summary.isEmpty { problems.append("\(name): a group needs a doc comment, its summary") }
      groups.append(.init(name: name, summary: summary))
    }

    var functions: [HSRScriptInterface.Function] = []
    for namespace in collector.order where namespaces.contains(namespace) {
      let bodies = collector.bodies[namespace] ?? []
      let helpers = Self.helpers(in: bodies).merging(Self.helpers(in: collector.bodies[module] ?? [])) { own, _ in own }
      for body in bodies {
        for function in body.functions where ScriptDeclarationCollector.isPublic(function.modifiers) {
          let place = "\(namespace).\(function.name.text)"
          guard ScriptDeclarationCollector.isStatic(function.modifiers) else {
            warnings.append("\(place) is not static, so scripts cannot call it; it is left out")
            continue
          }
          do {
            functions.append(try self.function(
              function, namespace: namespace, group: namespace == module ? nil : namespace, helpers: helpers))
          } catch let error as ScriptInterfaceExtractionError {
            problems += error.problems.map { "\(place): \($0)" }
          }
        }
      }
    }

    var types: [HSRScriptInterface.DataType] = []
    for name in collector.order where !namespaces.contains(name) && !name.hasSuffix(".CodingKeys") {
      let bodies = collector.bodies[name] ?? []
      guard let declaration = bodies.first(where: { $0.kind != .extension_ }) else { continue }
      guard declaration.isPublic else { continue }
      let root = String(name.split(separator: ".").first ?? "")
      let group = groupTypes.contains(root) ? root : nil
      do {
        let keys = Self.codingKeys(collector.bodies["\(name).CodingKeys"] ?? [])
        types.append(try dataType(name, bodies: bodies, keys: keys, group: group, warnings: &warnings))
      } catch let error as ScriptInterfaceExtractionError {
        problems += error.problems.map { "\(name): \($0)" }
      }
    }
    // A type nested in a namespace other than the module's or a group's
    // has nowhere to live in the generated module.
    for type in types {
      let parent = type.name.split(separator: ".").dropLast().joined(separator: ".")
      if !parent.isEmpty, !namespaces.contains(parent), !types.contains(where: { $0.name == parent }) {
        problems.append("\(type.name): it is nested in \(parent), which is not a public data type or namespace")
      }
    }
    guard problems.isEmpty else { throw ScriptInterfaceExtractionError(problems: problems) }
    let interface = HSRScriptInterface(module: module, groups: groups, functions: functions, types: types)
    do {
      try HSRScriptInterfaceRules.validateForPackaging(interface)
    } catch {
      throw ScriptInterfaceExtractionError(problems: ["\(error)"])
    }
    return Result(interface: interface, warnings: warnings)
  }

  /// The first sentence of `text`: up to its first `. ` or its end.
  static func firstSentence(_ text: String) -> String {
    guard let end = text.range(of: ". ") else { return text }
    return String(text[..<end.lowerBound]) + "."
  }

  // MARK: - Functions

  /// A helper that forwards to `HSRRemoteCall.call`: its plugin, and which
  /// of its parameters (by position) carry the operation, request and machine.
  struct Helper {
    var plugin: String
    var parameters: [String]
    var operation: Int
    var request: Int
    var machine: Int?
  }

  /// The static helpers of `bodies` that forward to `HSRRemoteCall.call`.
  static func helpers(in bodies: [ScriptDeclarationCollector.Body]) -> [String: Helper] {
    var helpers: [String: Helper] = [:]
    for body in bodies {
      for function in body.functions where ScriptDeclarationCollector.isStatic(function.modifiers) {
        guard let call = remoteCall(in: function) else { continue }
        let names = function.signature.parameterClause.parameters.map { ($0.secondName ?? $0.firstName).text }
        func index(_ label: String) -> Int? {
          guard let expression = call.argument(label) else { return nil }
          return names.firstIndex(of: expression.trimmedDescription)
        }
        guard case .literal(let plugin) = call.plugin, let operation = index("operation"), let request = index("request")
        else { continue }
        helpers[function.name.text] = Helper(
          plugin: plugin, parameters: names, operation: operation, request: request, machine: index("on"))
      }
    }
    return helpers
  }

  /// One `HSRRemoteCall.call(...)` expression's arguments.
  struct RemoteCall {
    enum Plugin { case literal(String), other }
    var plugin: Plugin
    var arguments: LabeledExprListSyntax

    func argument(_ label: String) -> ExprSyntax? {
      arguments.first { $0.label?.text == label }?.expression
    }
  }

  /// The single expression a function body consists of, without `return`,
  /// `try`, `await` or `_ =`.
  static func soleExpression(of function: FunctionDeclSyntax) -> ExprSyntax? {
    guard let statements = function.body?.statements, statements.count == 1, let item = statements.first?.item
    else { return nil }
    var expression: ExprSyntax
    if let returned = item.as(ReturnStmtSyntax.self) {
      guard let value = returned.expression else { return nil }
      expression = value
    } else if let value = item.as(ExprSyntax.self) {
      expression = value
    } else {
      return nil
    }
    // `_ = try call(...)` parses as a sequence `_`, `=`, `try call(...)`.
    if let sequence = expression.as(SequenceExprSyntax.self), sequence.elements.count == 3,
      sequence.elements.first?.is(DiscardAssignmentExprSyntax.self) == true,
      let last = sequence.elements.last
    {
      expression = last
    }
    while true {
      if let tried = expression.as(TryExprSyntax.self) { expression = tried.expression; continue }
      if let awaited = expression.as(AwaitExprSyntax.self) { expression = awaited.expression; continue }
      break
    }
    return expression
  }

  /// The `HSRRemoteCall.call` a function's body is, if it is one.
  static func remoteCall(in function: FunctionDeclSyntax) -> RemoteCall? {
    guard let call = soleExpression(of: function)?.as(FunctionCallExprSyntax.self),
      call.calledExpression.trimmedDescription == "HSRRemoteCall.call"
    else { return nil }
    let plugin = call.arguments.first { $0.label?.text == "plugin" }?.expression
    return RemoteCall(plugin: Self.stringLiteral(plugin).map(RemoteCall.Plugin.literal) ?? .other, arguments: call.arguments)
  }

  /// `syntax` on one line: its tokens as written, each run of whitespace,
  /// newlines and comments between them one space; text inside a token
  /// (a string literal's) is kept exactly.
  static func oneLine(_ syntax: some SyntaxProtocol) -> String {
    var text = ""
    var spaceBefore = false
    var previous = ""
    for token in syntax.tokens(viewMode: .sourceAccurate) {
      let spaced = spaceBefore || !token.leadingTrivia.isEmpty
      // No space just inside brackets and parentheses, or before a comma.
      if spaced, !text.isEmpty, !["(", "["].contains(previous), ![")", "]", ","].contains(token.text) {
        text += " "
      }
      text += token.text
      previous = token.text
      spaceBefore = !token.trailingTrivia.isEmpty
    }
    return text
  }

  static func stringLiteral(_ expression: ExprSyntax?) -> String? {
    guard let literal = expression?.as(StringLiteralExprSyntax.self), literal.segments.count == 1,
      let segment = literal.segments.first?.as(StringSegmentSyntax.self)
    else { return nil }
    return segment.content.text
  }

  /// One public static function as the interface declares it.
  private func function(
    _ declaration: FunctionDeclSyntax, namespace: String, group: String?, helpers: [String: Helper]
  ) throws -> HSRScriptInterface.Function {
    var problems: [String] = []
    let description = ScriptDeclarationCollector.documentation(declaration.leadingTrivia)
    if description.isEmpty { problems.append("it has no doc comment; its description is what the model reads") }
    if !declaration.signature.parameterClause.parameters.isEmpty, declaration.genericParameterClause != nil {
      problems.append("it is generic; an interface function names its types")
    }
    let parameters = declaration.signature.parameterClause.parameters.map { parameter in
      HSRScriptInterface.Parameter(
        label: parameter.secondName == nil ? nil : parameter.firstName.text,
        name: (parameter.secondName ?? parameter.firstName).text,
        type: Self.oneLine(parameter.type),
        defaultValue: parameter.defaultValue.map { Self.oneLine($0.value) })
    }
    let names = Set(parameters.map(\.name))
    var returns = declaration.signature.returnClause?.type.trimmedDescription
    if returns == "Void" || returns == "()" { returns = nil }
    let isAsync = declaration.signature.effectSpecifiers?.asyncSpecifier != nil

    var plugin: String?
    var operation: String?
    var request: String?
    var machine: String?
    if let call = Self.remoteCall(in: declaration) {
      if case .literal(let name) = call.plugin { plugin = name } else { problems.append("its plugin is not a string literal") }
      operation = Self.stringLiteral(call.argument("operation"))
      if operation == nil { problems.append("its operation is not a string literal") }
      request = call.argument("request").map(Self.oneLine)
      machine = call.argument("on")?.trimmedDescription
      for label in ["component", "appID"] where call.argument(label) != nil {
        problems.append("it passes \(label):, which a script module cannot")
      }
    } else if let call = Self.soleExpression(of: declaration)?.as(FunctionCallExprSyntax.self),
      let helper = helpers[call.calledExpression.trimmedDescription.replacingOccurrences(of: "Self.", with: "")]
    {
      let arguments = Array(call.arguments)
      func argument(_ index: Int) -> ExprSyntax? { index < arguments.count ? arguments[index].expression : nil }
      plugin = helper.plugin
      operation = Self.stringLiteral(argument(helper.operation))
      if operation == nil { problems.append("the operation it passes to its helper is not a string literal") }
      request = argument(helper.request).map(Self.oneLine)
      machine = helper.machine.flatMap(argument)?.trimmedDescription
    } else {
      problems.append(
        "its body is not one HSRRemoteCall.call(plugin:operation:request:on:as:), or a call to a static helper that is")
    }
    if machine == "nil" { machine = nil }
    if let machine, !names.contains(machine) { problems.append("its machine \(machine) is not one of its parameters") }
    if let request, !HSRScriptInterfaceRules.isExpression(request) {
      problems.append("its request \(request) is not a simple expression of its parameters")
    }
    if let plugin, plugin != app { problems.append("it calls the plugin \(plugin), not its App's (\(app))") }
    guard problems.isEmpty, let plugin, let operation, let request else {
      throw ScriptInterfaceExtractionError(problems: problems)
    }
    return HSRScriptInterface.Function(
      namespace: namespace, name: declaration.name.text, group: group, parameters: parameters, returns: returns,
      isAsync: isAsync, description: description, plugin: plugin, operation: operation, request: request,
      machine: machine)
  }

  // MARK: - Data types

  private func dataType(
    _ name: String, bodies: [ScriptDeclarationCollector.Body], keys: [String: String], group: String?,
    warnings: inout [String]
  ) throws -> HSRScriptInterface.DataType {
    guard let declaration = bodies.first(where: { $0.kind != .extension_ }) else {
      throw ScriptInterfaceExtractionError(problems: ["it is only extended here, never declared"])
    }
    let inherited = bodies.flatMap(\.inherited)
    var conformances = inherited.filter { HSRScriptInterfaceRules.conformances.contains($0) }
    let properties = bodies.flatMap(\.properties)
    let functions = bodies.flatMap(\.functions).filter { ScriptDeclarationCollector.isPublic($0.modifiers) }
    if !functions.isEmpty {
      warnings.append("\(name)'s methods (\(functions.map(\.name.text).joined(separator: ", "))) stay in the App: scripts get its data only")
    }
    switch declaration.kind {
    case .structure:
      let fields = try storedFields(properties: properties, initializers: bodies.flatMap(\.initializers), keys: keys)
      if !inherited.contains("HSRRequest"), fields.count == 1, fields[0].name == "rawValue", fields[0].type == "String" {
        return .init(
          name: name, group: group, description: declaration.documentation,
          kind: .stringValue(constants(name, properties: properties)), conformances: conformances)
      }
      if conformances.contains("Identifiable"), !fields.contains(where: { $0.name == "id" }) {
        warnings.append("\(name) is Identifiable through a computed id, which stays in the App; scripts get it without")
        conformances.removeAll { $0 == "Identifiable" }
      }
      if inherited.contains("HSRRequest") {
        // A request's options, set in any order (PLUGIN_ARCHITECTURE.md,
        // Order-free calls): an optional field without a value starts nil.
        let defaulted = fields.map { field in
          var field = field
          if field.defaultValue == nil, field.type.hasSuffix("?") { field.defaultValue = "nil" }
          return field
        }
        return .init(
          name: name, group: group, description: declaration.documentation, kind: .request(defaulted),
          conformances: conformances)
      }
      return .init(
        name: name, group: group, description: declaration.documentation, kind: .structure(fields),
        conformances: conformances)
    case .enumeration:
      let cases = bodies.flatMap(\.cases)
      let documentation = bodies.reduce(into: [String: String]()) { $0.merge($1.caseDocumentation) { first, _ in first } }
      if cases.contains(where: { $0.parameterClause != nil }) {
        var fields: [HSRScriptInterface.Field] = []
        for item in cases {
          guard let parameters = item.parameterClause?.parameters, parameters.count == 1, let only = parameters.first else {
            throw ScriptInterfaceExtractionError(problems: ["its case \(item.name.text) must hold exactly one value"])
          }
          fields.append(.init(
            name: item.name.text, type: only.type.trimmedDescription, key: keys[item.name.text],
            defaultValue: only.defaultValue.map { Self.oneLine($0.value) },
            description: documentation[item.name.text] ?? ""))
        }
        return .init(name: name, group: group, description: declaration.documentation, kind: .union(fields), conformances: conformances)
      }
      guard let rawType = inherited.first(where: { ["String", "Int", "Int64", "UInt8", "Double"].contains($0) }) else {
        throw ScriptInterfaceExtractionError(problems: ["an enumeration needs a raw type (String or Int) or one value per case"])
      }
      var next = 0
      let values = cases.map { item -> HSRScriptInterface.Case in
        let raw: String
        if let value = item.rawValue?.value.trimmedDescription {
          raw = value
          if let number = Int(value) { next = number + 1 }
        } else if rawType == "String" {
          raw = "\"\(item.name.text.trimmingCharacters(in: CharacterSet(charactersIn: "`")))\""
        } else {
          raw = String(next)
          next += 1
        }
        return .init(name: item.name.text, rawValue: raw, description: documentation[item.name.text] ?? "")
      }
      return .init(
        name: name, group: group, description: declaration.documentation,
        kind: .enumeration(rawType: rawType, cases: values), conformances: conformances)
    case .other, .extension_:
      throw ScriptInterfaceExtractionError(problems: ["only structures and enumerations can be data types"])
    }
  }

  /// A structure's stored properties, in order, with their keys and the
  /// defaults its public initializer gives them.
  private func storedFields(
    properties: [VariableDeclSyntax], initializers: [InitializerDeclSyntax], keys: [String: String]
  ) throws -> [HSRScriptInterface.Field] {
    var defaults: [String: String] = [:]
    for initializer in initializers where ScriptDeclarationCollector.isPublic(initializer.modifiers) {
      for parameter in initializer.signature.parameterClause.parameters {
        if let value = parameter.defaultValue?.value.trimmedDescription {
          let name = (parameter.secondName ?? parameter.firstName).text
          if defaults[name] == nil { defaults[name] = value }
        }
      }
    }
    var fields: [HSRScriptInterface.Field] = []
    var problems: [String] = []
    for property in properties where !ScriptDeclarationCollector.isStatic(property.modifiers) {
      let documentation = ScriptDeclarationCollector.documentation(property.leadingTrivia)
      let indirect = property.attributes.contains { $0.trimmedDescription.hasPrefix("@HSRIndirect") }
      let otherAttributes = property.attributes.filter { !$0.trimmedDescription.hasPrefix("@HSRIndirect") }
      for binding in property.bindings {
        // Computed properties are code: they stay in the App.
        if let accessors = binding.accessorBlock, !accessors.trimmedDescription.contains("willSet"),
          !accessors.trimmedDescription.contains("didSet")
        {
          continue
        }
        guard let field = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text else { continue }
        guard let type = binding.typeAnnotation?.type.trimmedDescription else {
          problems.append("its stored property \(field) needs a written type")
          continue
        }
        if !otherAttributes.isEmpty {
          problems.append("its stored property \(field) has an attribute other than @HSRIndirect")
        }
        fields.append(.init(
          name: field, type: type, key: nil,
          defaultValue: binding.initializer?.value.trimmedDescription ?? defaults[field],
          isIndirect: indirect, description: documentation))
      }
    }
    // Scripts get a memberwise initializer, whose arguments follow the
    // properties' order: the module's own functions, copied as they are
    // written, call it with the declared initializer's.
    let order = fields.map(\.name)
    for initializer in initializers where ScriptDeclarationCollector.isPublic(initializer.modifiers) {
      let places = initializer.signature.parameterClause.parameters.compactMap { order.firstIndex(of: $0.firstName.text) }
      if let (first, second) = zip(places, places.dropFirst()).first(where: { $0 > $1 }) {
        problems.append(
          "its public initializer takes \(order[first]) before \(order[second]), which is declared first; "
            + "declare the properties in the initializer's order")
      }
    }
    fields = fields.map { field in
      var field = field
      field.key = keys[field.name]
      return field
    }
    guard problems.isEmpty else { throw ScriptInterfaceExtractionError(problems: problems) }
    return fields
  }

  /// The raw values of a `CodingKeys` enumeration's cases that differ from
  /// their names, by case.
  static func codingKeys(_ bodies: [ScriptDeclarationCollector.Body]) -> [String: String] {
    var keys: [String: String] = [:]
    for item in bodies.flatMap(\.cases) {
      if let raw = stringLiteral(item.rawValue?.value), raw != item.name.text { keys[item.name.text] = raw }
    }
    return keys
  }

  /// A string value's known values: its `static let x = Self(rawValue: "…")`.
  private func constants(_ name: String, properties: [VariableDeclSyntax]) -> [HSRScriptInterface.Case] {
    var cases: [HSRScriptInterface.Case] = []
    for property in properties where ScriptDeclarationCollector.isStatic(property.modifiers) {
      for binding in property.bindings {
        guard let field = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text,
          let call = binding.initializer?.value.as(FunctionCallExprSyntax.self),
          let raw = call.arguments.first(where: { $0.label?.text == "rawValue" })?.expression.trimmedDescription
        else { continue }
        cases.append(.init(name: field, rawValue: raw, description: ScriptDeclarationCollector.documentation(property.leadingTrivia)))
      }
    }
    return cases
  }
}

/// Why a script API could not be extracted: every problem found, each
/// naming its declaration.
public struct ScriptInterfaceExtractionError: Error, CustomStringConvertible, Sendable {
  public var problems: [String]

  public var description: String {
    "The script API breaks the interface rules (PLUGIN_ARCHITECTURE.md, Script interfaces):\n"
      + problems.map { "- \($0)" }.joined(separator: "\n")
  }
}
