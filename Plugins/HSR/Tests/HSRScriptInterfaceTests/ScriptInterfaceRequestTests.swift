import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

/// Request types (PLUGIN_ARCHITECTURE.md, Order-free calls): a function
/// takes its many options as one value whose fields are set in any order.
@Suite("Script interface requests")
struct ScriptInterfaceRequestTests {
  static let source = """
    public enum HSRBuild {
      /// Where a build's compiler comes from.
      public enum Toolchain: Codable, Sendable, Equatable {
        /// A swiftly toolchain; the one in use when empty.
        case swiftly(String = "")
        case path(String)
      }

      /// The options of a build.
      public struct Build: HSRRequest, Equatable {
        /// The package folder.
        public var package: String = "."
        public var product: String?
        public var toolchain: Toolchain? = nil
        public var arguments: [String] = []

        public init() {}
      }

      /// Builds the package.
      public static func build(_ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
        try HSRRemoteCall.call(plugin: "build-tools", operation: "build", request: request, on: machine, as: HSRCommandResult.self)
      }
    }
    """

  @Test("a structure conforming to HSRRequest is a request whose fields all have defaults")
  func extractsRequest() throws {
    let interface = try ScriptInterfaceExtractor(app: "build-tools", module: "HSRBuild")
      .extract(sources: [("Build.swift", Self.source)]).interface
    let build = try #require(interface.types.first { $0.name == "HSRBuild.Build" })
    #expect(build.conformances == ["Equatable"])
    #expect(build.kind == .request([
      .init(name: "package", type: "String", defaultValue: "\".\"", description: "The package folder."),
      .init(name: "product", type: "String?", defaultValue: "nil"),
      .init(name: "toolchain", type: "Toolchain?", defaultValue: "nil"),
      .init(name: "arguments", type: "[String]", defaultValue: "[]"),
    ]))
    let toolchain = try #require(interface.types.first { $0.name == "HSRBuild.Toolchain" })
    #expect(toolchain.kind == .union([
      .init(name: "swiftly", type: "String", defaultValue: "\"\"", description: "A swiftly toolchain; the one in use when empty."),
      .init(name: "path", type: "String"),
    ]))
    let function = try #require(interface.functions.first)
    #expect(function.header == "static func build(_ request: Build = Build()) throws -> HSRCommandResult")
    #expect(function.request == "request")
  }

  @Test("a rawValue request remains a request and drops a computed Identifiable conformance")
  func extractsRawValueRequest() throws {
    let source = """
      public enum HSRBuild {
        public struct Build: HSRRequest, Identifiable {
          public var rawValue: String = ""
          public var id: String { rawValue }
          public init() {}
        }
        /// Builds.
        public static func build(_ request: Build = Build()) throws -> HSRCommandResult {
          try HSRRemoteCall.call(plugin: "build-tools", operation: "build", request: request, as: HSRCommandResult.self)
        }
      }
      """
    let interface = try ScriptInterfaceExtractor(app: "build-tools", module: "HSRBuild")
      .extract(sources: [("Build.swift", source)]).interface
    let request = try #require(interface.types.first { $0.name == "HSRBuild.Build" })
    #expect(request.kind == .request([.init(name: "rawValue", type: "String", defaultValue: "\"\"")]))
    #expect(!request.conformances.contains("Identifiable"))
  }

  @Test("a request field without a default is refused, since a request is made with init()")
  func refusesFieldWithoutDefault() {
    let interface = HSRScriptInterface(
      module: "HSRBuild", functions: [],
      types: [.init(name: "HSRBuild.Build", kind: .request([.init(name: "product", type: "String")]))])
    #expect(throws: HSRScriptInterfaceError.self) { try HSRScriptInterfaceRules.validate(interface) }
  }

  @Test("reserved and duplicate request field names are refused, even when escaped")
  func refusesConflictingFields() {
    let testCases: [[HSRScriptInterface.Field]] = [
      [.init(name: "`encode`", type: "String", defaultValue: "\"\"")],
      [.init(name: "value", type: "String", defaultValue: "\"\""), .init(name: "`value`", type: "String", defaultValue: "\"\"")],
    ]
    for fields in testCases {
      let interface = HSRScriptInterface(
        module: "HSRBuild", functions: [], types: [.init(name: "HSRBuild.Build", kind: .request(fields))])
      #expect(throws: HSRScriptInterfaceError.self) { try HSRScriptInterfaceRules.validate(interface) }
    }
  }

  @Test("a request parameter counts as one option; a third optional parameter is refused")
  func optionLimit() throws {
    func function(_ optional: Int) -> HSRScriptInterface.Function {
      .init(
        namespace: "HSRBuild", name: "build",
        parameters: (0..<optional).map { .init(name: "option\($0)", type: "Int", defaultValue: "0") }
          + [.init(label: "on", name: "machine", type: "String?", defaultValue: "nil")],
        returns: nil, description: "Builds.", plugin: "build-tools", operation: "build", request: "option0",
        machine: "machine")
    }
    try HSRScriptInterfaceRules.validateForPackaging(HSRScriptInterface(module: "HSRBuild", functions: [function(2)]))
    let long = HSRScriptInterface(module: "HSRBuild", functions: [function(3)])
    #expect(throws: HSRScriptInterfaceError.self) { try HSRScriptInterfaceRules.validateForPackaging(long) }
    // An App packaged before the rule still loads.
    try HSRScriptInterfaceRules.validate(long)
  }

  @Test("a request's declaration shows its defaults and how to build it")
  func declaration() throws {
    let interface = try ScriptInterfaceExtractor(app: "build-tools", module: "HSRBuild")
      .extract(sources: [("Build.swift", Self.source)]).interface
    let function = try #require(interface.functions.first)
    let declarations = interface.typeDeclarations(for: function)
    let build = try #require(declarations.first { $0.contains("struct HSRBuild.Build") })
    #expect(build.contains("HSRBuild.Build().package(…)"))
    #expect(build.contains("  var product: String? = nil"))
    #expect(declarations.contains { $0.contains("  case swiftly(String = \"\")") })
  }
}
