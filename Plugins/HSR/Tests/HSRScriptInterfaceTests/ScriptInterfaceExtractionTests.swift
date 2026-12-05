import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Kten
import Testing

/// `hsr-package --script-api`: an App's interface comes out of its declared
/// script API (PLUGIN_ARCHITECTURE.md, Script interfaces).
@Suite("Script interface extraction")
struct ScriptInterfaceExtractionTests {
  /// The script SDK's sources, where Harmony's own Apps declare their APIs.
  static let sdk = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR", directoryHint: .isDirectory)

  static func source(_ name: String) throws -> (path: String, text: String) {
    let url = sdk.appending(path: name)
    return (url.path(percentEncoded: false), try String(contentsOf: url, encoding: .utf8))
  }

  @Test("ACS keeps deployments, production approvals and shared entry actions distinct")
  func acsRolloutOperations() throws {
    let sources = try ["HSRACS.swift", "HSRACS+Operations.swift", "SharedEntry.swift", "RegionPreparation.swift"].map {
      try Self.source("HSRACS/" + $0)
    }
    let interface = try ScriptInterfaceExtractor(app: "acs", module: "HSRACS").extract(sources: sources).interface
    let deploy = try #require(interface.functions.first { $0.name == "deploy" })
    let promote = try #require(interface.functions.first { $0.name == "promote" })
    let entry = try #require(interface.functions.first { $0.name == "sharedEntry" })
    #expect(deploy.operation == "rollouts.deploy")
    #expect(!deploy.request.contains("promote:"))
    #expect(promote.operation == "rollouts.promote")
    #expect(promote.request.contains("promote: true"))
    #expect(entry.operation == "fleet.entry")
    #expect(entry.request.contains("state: action.rawValue"))
    for (name, type) in [("composeBootRelease", "BootOptions"), ("sharedEntry", "EntryOptions"),
                         ("prepareRegion", "PreparationOptions")] {
      let function = try #require(interface.functions.first { $0.name == name })
      #expect(function.header.contains(type))
      let options = try #require(interface.types.first { $0.name == "HSRACS." + type })
      guard case .request = options.kind else {
        Issue.record("Missing request fields for \(name)")
        continue
      }
    }
  }

  @Test("Cairn's helper-forwarded functions become operations with their requests")
  func cairnThroughItsHelper() throws {
    let result = try ScriptInterfaceExtractor(app: "cairn", module: "HSRCairn").extract(sources: [try Self.source("HSRCairn/HSRCairn.swift")])
    let push = try #require(result.interface.functions.first { $0.name == "push" })
    #expect(push.qualifiedName == "HSRCairn.push")
    #expect(push.plugin == "cairn")
    #expect(push.operation == "push")
    #expect(push.request == "HSRPackageRequest(package: changeset, product: title, arguments: paths)")
    #expect(push.machine == "machine")
    #expect(push.returns == "HSRCommandResult")
    #expect(push.header == "static func push(title: String, paths: [String] = [], onto changeset: String? = nil) throws -> HSRCommandResult")
    let stats = try #require(result.interface.functions.first { $0.name == "stats" })
    #expect(stats.operation == "stats")
    #expect(stats.request == "request")
    #expect(result.interface.types.contains { $0.name == "HSRCairnStatsRequest" })
    #expect(result.interface.groups.isEmpty)
  }

  @Test("Harmony Server's nested requests and the structure it sends are data types")
  func harmonyServerTypes() throws {
    let result = try ScriptInterfaceExtractor(app: "harmony-server", module: "HSRHarmonyServer")
      .extract(sources: [try Self.source("HSRHarmonyServer/HSRHarmonyServer.swift")])
    let logs = try #require(result.interface.types.first { $0.name == "HSRHarmonyServer.Logs" })
    guard case .request(let options) = logs.kind else {
      Issue.record("HSRHarmonyServer.Logs is not a request: \(logs.kind)")
      return
    }
    #expect(options.map(\.name) == ["since", "grep", "lines", "json"])
    let request = try #require(result.interface.types.first { $0.name == "HSRHarmonyServerRequest" })
    guard case .structure(let fields) = request.kind else {
      Issue.record("HSRHarmonyServerRequest is not a structure: \(request.kind)")
      return
    }
    #expect(fields.map(\.name) == [
      "json", "since", "grep", "lines", "name", "value", "by", "conversation", "purpose", "top", "calls",
    ])
    #expect(fields.allSatisfy { $0.defaultValue == "nil" })
    #expect(result.interface.functions.contains { $0.qualifiedName == "HSRHarmonyServer.status" })
  }

  @Test("a data type whose initializer takes its properties in another order is refused")
  func initializerOrder() throws {
    let source = """
      public struct HSRStoreRequest: Codable, Sendable {
        public var after: Int?
        public var stream: String?
        public init(stream: String? = nil, after: Int? = nil) { self.stream = stream; self.after = after }
      }
      public enum HSRStore {
        /// Reads a stream.
        public static func read(_ stream: String) throws -> HSRCommandResult {
          try HSRRemoteCall.call(plugin: "store", operation: "read", request: HSRStoreRequest(stream: stream, after: 1), as: HSRCommandResult.self)
        }
      }
      """
    let error = try #require(throws: ScriptInterfaceExtractionError.self) {
      try ScriptInterfaceExtractor(app: "store", module: "HSRStore").extract(sources: [("Store.swift", source)])
    }
    #expect("\(error)".contains("takes stream before after"))
  }

  @Test("an enumeration nested in the module is a data type with its cases")
  func nestedEnumeration() throws {
    let source = """
      public enum HSRStore {
        public enum Target: String, Codable, Sendable { case server, mac = "macOS" }
        /// Its state.
        public static func status(_ target: Target) throws -> HSRCommandResult {
          try HSRRemoteCall.call(plugin: "store", operation: "status", request: target, as: HSRCommandResult.self)
        }
      }
      """
    let interface = try ScriptInterfaceExtractor(app: "store", module: "HSRStore")
      .extract(sources: [("Store.swift", source)]).interface
    let target = try #require(interface.types.first { $0.name == "HSRStore.Target" })
    #expect(target.kind == .enumeration(rawType: "String", cases: [
      .init(name: "server", rawValue: "\"server\""), .init(name: "mac", rawValue: "\"macOS\""),
    ]))
  }

  @Test("a group's functions, types and summary; coding keys; a string value")
  func groups() throws {
    let source = """
      /// Storage. Everything about buckets.
      public enum Storage: HSRToolGroup {
        /// Lists the buckets.
        public static func buckets(prefix: String? = nil, on machine: String? = nil) async throws -> Storage.Listing {
          try HSRRemoteCall.call(plugin: "store", operation: "s3 list-buckets", request: Storage.ListInput(prefix: prefix), on: machine, as: Storage.Listing.self)
        }
      }
      extension Storage {
        public struct ListInput: Codable, Sendable {
          public var prefix: String?
          enum CodingKeys: String, CodingKey { case prefix = "Prefix" }
        }
        public struct Listing: Codable, Sendable { public var names: [String]? }
        public struct Kind: Codable, Sendable, Hashable {
          public let rawValue: String
          public static let cold = Kind(rawValue: "COLD")
        }
      }
      /// The store.
      public enum HSRStore {
        /// Says hello.
        public static func hello() throws { _ = try HSRRemoteCall.call(plugin: "store", operation: "hello", request: [String](), as: HSRNoAnswer.self) }
      }
      """
    let result = try ScriptInterfaceExtractor(app: "store", module: "HSRStore").extract(sources: [("Store.swift", source)])
    let interface = result.interface
    #expect(interface.groups == [.init(name: "Storage", summary: "Storage.")])
    let buckets = try #require(interface.functions.first { $0.name == "buckets" })
    #expect(buckets.group == "Storage")
    #expect(buckets.isAsync)
    #expect(buckets.qualifiedName == "Storage.buckets")
    #expect(interface.group(named: "HSRStore.Storage")?.module(in: interface) == "HSRStoreStorage")
    let input = try #require(interface.types.first { $0.name == "Storage.ListInput" })
    #expect(input.group == "Storage")
    #expect(input.kind == .structure([.init(name: "prefix", type: "String?", key: "Prefix")]))
    let kind = try #require(interface.types.first { $0.name == "Storage.Kind" })
    #expect(kind.kind == .stringValue([.init(name: "cold", rawValue: "\"COLD\"")]))
    #expect(kind.conformances == ["Hashable"])
    let hello = try #require(interface.functions.first { $0.name == "hello" })
    #expect(hello.returns == nil)
    #expect(hello.group == nil)
  }

  @Test("a body that is code, not one call, is refused with its name")
  func refusesCode() throws {
    let source = """
      /// The store.
      public enum HSRStore {
        /// Joins two names locally.
        public static func direct(_ one: String, _ other: String) -> String { "@" + [one, other].sorted().joined(separator: "+") }
      }
      """
    #expect {
      try ScriptInterfaceExtractor(app: "store", module: "HSRStore").extract(sources: [("Store.swift", source)])
    } throws: { error in
      "\(error)".contains("HSRStore.direct: its body is not one HSRRemoteCall.call")
    }
  }

  @Test("a package with an interface round-trips through Kten; one without still decodes")
  func packageRoundTrip() throws {
    let interface = HSRScriptInterface(module: "HSRStore", functions: [
      .init(namespace: "HSRStore", name: "hello", parameters: [], returns: nil, description: "Says hello.",
        plugin: "store", operation: "hello", request: "[String]()")
    ])
    let package = HSRAppPackage(
      id: "store", name: "Store", version: "26.11.5", summary: "s", description: "d",
      plugin: Data([0, 97, 115, 109]), module: "HSRStore", scriptInterface: interface)
    try package.validate()
    let decoded = try KtenDecoder().decode(HSRAppPackage.self, from: try KtenEncoder().encode(package))
    #expect(decoded.scriptInterface == interface)
    var old = package
    old.scriptInterface = nil
    let oldDecoded = try KtenDecoder().decode(HSRAppPackage.self, from: try KtenEncoder().encode(old))
    #expect(oldDecoded.scriptInterface == nil)
  }
}
