/// What a script interface may hold (PLUGIN_ARCHITECTURE.md, Script
/// interfaces). Harmony compiles the module it writes from an interface on
/// the person's computer, so an interface only ever carries names, type
/// spellings and simple expressions over a function's own parameters: no
/// closures, statements, attributes, macros or string interpolation.
public enum HSRScriptInterfaceRules {
  /// The protocols a data type may declare beyond `Codable` and `Sendable`:
  /// the ones Swift derives without code.
  public static let conformances: Set<String> = ["Equatable", "Hashable", "Identifiable", "CaseIterable"]
  /// The most optional parameters a function takes besides its machine one.
  public static let maximumOptionalParameters = 2

  /// Checks an interface that is being packaged: ``validate(_:)``, and how
  /// its functions are called.
  ///
  /// Order-free calls: Swift requires labeled arguments in declaration
  /// order, and models do not keep long orders, so a function takes at most
  /// ``maximumOptionalParameters`` optional ones (its machine aside); more
  /// options are modifiers on a returned value, or fields of a request type
  /// (``HSRScriptInterface/DataType/Kind/request(_:)``), which the function
  /// takes as one parameter that counts once (PLUGIN_ARCHITECTURE.md,
  /// Order-free calls). An App packaged before the rule still works, so an
  /// installed one is not held to it.
  ///
  /// - Throws: ``HSRScriptInterfaceError`` naming the first thing that breaks
  ///   a rule.
  public static func validateForPackaging(_ interface: HSRScriptInterface) throws {
    try validate(interface)
    for function in interface.functions {
      let optional = function.parameters.filter { $0.defaultValue != nil && $0.name != function.machine }
      guard optional.count <= maximumOptionalParameters else {
        throw HSRScriptInterfaceError.invalid(
          "function \(function.qualifiedName)",
          .tooManyOptionals(optional.map { $0.label ?? $0.name }, maximum: maximumOptionalParameters))
      }
    }
  }

  /// Checks every name, type and expression of `interface`: what an
  /// installed App must keep to for Harmony to compile its module safely.
  ///
  /// - Throws: ``HSRScriptInterfaceError`` naming the first thing that breaks
  ///   a rule.
  public static func validate(_ interface: HSRScriptInterface) throws {
    guard interface.format == HSRScriptInterface.currentFormat else {
      throw HSRScriptInterfaceError.unsupportedFormat(interface.format)
    }
    try identifier(interface.module, "module")
    var groups: Set<String> = []
    for group in interface.groups {
      try identifier(group.name, "group")
      guard groups.insert(group.name).inserted else { throw HSRScriptInterfaceError.duplicate("group \(group.name)") }
    }
    var names: Set<String> = []
    for function in interface.functions {
      let place = "function \(function.qualifiedName)"
      try qualifiedName(function.namespace, place)
      try identifier(function.name, place)
      if let group = function.group, !groups.contains(group) {
        throw HSRScriptInterfaceError.unknownGroup(group, place)
      }
      guard names.insert(function.qualifiedName + "(" + function.parameters.map { ($0.label ?? $0.name) + ":" }.joined() + ")").inserted
      else { throw HSRScriptInterfaceError.duplicate(place) }
      for parameter in function.parameters {
        if let label = parameter.label, label != "_" { try identifier(label, place) }
        try identifier(parameter.name, place)
        try type(parameter.type, place)
        if let value = parameter.defaultValue { try expression(value, place) }
      }
      if let machine = function.machine, !function.parameters.contains(where: { $0.name == machine }) {
        throw HSRScriptInterfaceError.invalid(place, .machineNotAParameter(machine))
      }
      if let returns = function.returns { try type(returns, place) }
      guard !function.plugin.isEmpty, HSRAppPackage.isValidID(function.plugin) || function.plugin == "HSR" else {
        throw HSRScriptInterfaceError.invalid(place, .pluginNotAnApp(function.plugin))
      }
      try plainString(function.operation, place)
      try expression(function.request, place)
    }
    var types: Set<String> = []
    for dataType in interface.types {
      let place = "type \(dataType.name)"
      try qualifiedName(dataType.name, place)
      guard types.insert(dataType.name).inserted else { throw HSRScriptInterfaceError.duplicate(place) }
      if let group = dataType.group, !groups.contains(group) { throw HSRScriptInterfaceError.unknownGroup(group, place) }
      for conformance in dataType.conformances where !conformances.contains(conformance) {
        throw HSRScriptInterfaceError.invalid(place, .conformanceRefused(conformance))
      }
      switch dataType.kind {
      case .structure(let fields), .union(let fields), .request(let fields):
        for field in fields {
          try identifier(field.name, place)
          try type(field.type, place)
          if let key = field.key { try plainString(key, place) }
          if let value = field.defaultValue { try expression(value, place) }
        }
        if case .request(let fields) = dataType.kind { try request(fields, place) }
      case .enumeration(let rawType, let cases):
        try type(rawType, place)
        for item in cases {
          try identifier(item.name, place)
          try expression(item.rawValue, place)
        }
      case .stringValue(let cases):
        for item in cases {
          try identifier(item.name, place)
          try expression(item.rawValue, place)
        }
      }
    }
  }

  /// The names a request's field may not have: its generated members'.
  public static let reservedRequestFields: Set<String> = ["init", "self", "Type", "encode"]

  /// A request's fields: each has a default, since a request is made with
  /// `init()` and changed field by field, and none is boxed or reserved.
  private static func request(_ fields: [HSRScriptInterface.Field], _ place: String) throws {
    var names: Set<String> = []
    for field in fields {
      let name = field.name.hasPrefix("`") && field.name.hasSuffix("`")
        ? String(field.name.dropFirst().dropLast()) : field.name
      guard field.defaultValue != nil || field.type.hasSuffix("?") else {
        throw HSRScriptInterfaceError.invalid(place, .fieldWithoutDefault(field.name))
      }
      guard !field.isIndirect else {
        throw HSRScriptInterfaceError.invalid(place, .fieldIndirect(field.name))
      }
      guard !reservedRequestFields.contains(name) else {
        throw HSRScriptInterfaceError.invalid(place, .fieldNameReserved(field.name))
      }
      guard names.insert(name).inserted else { throw HSRScriptInterfaceError.duplicate("\(place) field \(name)") }
    }
  }

  /// A Swift identifier, optionally in backticks.
  public static func isIdentifier(_ text: String) -> Bool {
    var name = Substring(text)
    if name.hasPrefix("`"), name.hasSuffix("`"), name.count > 2 { name = name.dropFirst().dropLast() }
    guard let first = name.unicodeScalars.first, first == "_" || isLetter(first) else { return false }
    return name.unicodeScalars.allSatisfy { $0 == "_" || isLetter($0) || isDigit($0) }
  }

  private static func identifier(_ text: String, _ place: String) throws {
    guard isIdentifier(text) else { throw HSRScriptInterfaceError.invalid(place, .notAnIdentifier(text)) }
  }

  /// `HSRHarmonyServer.Target`: identifiers joined by dots.
  private static func qualifiedName(_ text: String, _ place: String) throws {
    for part in text.split(separator: ".", omittingEmptySubsequences: false) { try identifier(String(part), place) }
  }

  /// A type as Swift spells it: names, generic arguments, optionals,
  /// arrays, dictionaries and tuples.
  private static func type(_ text: String, _ place: String) throws {
    let allowed: Set<Unicode.Scalar> = [".", "?", "[", "]", ":", ",", "<", ">", "(", ")", " ", "_", "`"]
    guard !text.isEmpty, text.unicodeScalars.allSatisfy({ isLetter($0) || isDigit($0) || allowed.contains($0) }) else {
      throw HSRScriptInterfaceError.invalid(place, .notAType(text))
    }
  }

  /// Text without control characters or quotes, as operation names and keys are.
  private static func plainString(_ text: String, _ place: String) throws {
    guard !text.isEmpty, text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0 != "\"" && $0 != "\\" }) else {
      throw HSRScriptInterfaceError.invalid(place, .unsafeString(text))
    }
  }

  /// A simple expression: names, numbers, string literals without
  /// interpolation, member access, calls with labels, arrays and
  /// dictionaries. No closures, statements, attributes or macros.
  public static func isExpression(_ text: String) -> Bool {
    let allowed: Set<Unicode.Scalar> = [".", "?", "!", "[", "]", ":", ",", "(", ")", " ", "_", "-", "+", "`", "&", "|", "<", ">"]
    var scalars = text.unicodeScalars.makeIterator()
    var sawAny = false
    while let scalar = scalars.next() {
      sawAny = true
      if scalar == "\"" {
        // A one-line string literal: escapes, never `\(`.
        var closed = false
        while let inner = scalars.next() {
          if inner == "\"" { closed = true; break }
          if inner.value < 0x20 { return false }
          if inner == "\\" {
            guard let escaped = scalars.next(), escaped != "(" else { return false }
          }
        }
        guard closed else { return false }
        continue
      }
      guard isLetter(scalar) || isDigit(scalar) || allowed.contains(scalar) else { return false }
    }
    // No `=` outside a string literal: an expression here never assigns.
    return sawAny
  }

  private static func expression(_ text: String, _ place: String) throws {
    guard isExpression(text) else { throw HSRScriptInterfaceError.invalid(place, .notAnExpression(text)) }
  }

  private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
    (scalar >= "a" && scalar <= "z") || (scalar >= "A" && scalar <= "Z")
  }

  private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { scalar >= "0" && scalar <= "9" }
}

/// The rule a declaration of a script interface breaks.
public enum HSRScriptInterfaceProblem: Equatable, Sendable, CustomStringConvertible {
  case tooManyOptionals([String], maximum: Int)
  case machineNotAParameter(String)
  case pluginNotAnApp(String)
  case conformanceRefused(String)
  case fieldWithoutDefault(String)
  case fieldIndirect(String)
  case fieldNameReserved(String)
  case notAnIdentifier(String)
  case notAType(String)
  case unsafeString(String)
  case notAnExpression(String)

  public var description: String {
    switch self {
    case .tooManyOptionals(let names, let maximum):
      "it has \(names.count) optional parameters (\(names.joined(separator: ", "))); "
        + "at most \(maximum) are allowed, since their order must be kept: "
        + "take the rest as one request parameter (a struct conforming to HSRRequest, all fields defaulted), "
        + "or make them modifiers on a returned value"
    case .machineNotAParameter(let machine): "its machine parameter \(machine) is not one of its parameters"
    case .pluginNotAnApp(let plugin): "its plugin \(plugin) is not an App id"
    case .conformanceRefused(let conformance): "it may not conform to \(conformance)"
    case .fieldWithoutDefault(let name):
      "its field \(name) has no default; every field of a request needs one, since it is made with init()"
    case .fieldIndirect(let name): "its field \(name) is indirect, which a request's field may not be"
    case .fieldNameReserved(let name): "its field \(name) has a name its generated members use"
    case .notAnIdentifier(let text): "\(text) is not a Swift identifier"
    case .notAType(let text): "\(text) is not a type"
    case .unsafeString(let text): "\(text) may not hold quotes, backslashes or control characters"
    case .notAnExpression(let text): "\(text) is not a simple expression"
    }
  }
}

/// Why a script interface was refused.
public enum HSRScriptInterfaceError: Error, Equatable, Sendable, CustomStringConvertible {
  case unsupportedFormat(Int)
  /// The declaration at the named place breaks a rule.
  case invalid(String, HSRScriptInterfaceProblem)
  case duplicate(String)
  case unknownGroup(String, String)

  public var description: String {
    switch self {
    case .unsupportedFormat(let format):
      "The script interface has format \(format); Harmony reads \(HSRScriptInterface.currentFormat)."
    case .invalid(let place, let problem): "The script interface's \(place) is invalid: \(problem)."
    case .duplicate(let place): "The script interface declares \(place) twice."
    case .unknownGroup(let group, let place): "The script interface's \(place) names the undeclared group \(group)."
    }
  }
}
