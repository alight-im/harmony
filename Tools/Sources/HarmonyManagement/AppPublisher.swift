import Crypto
import Foundation
import HSRAppPackage
import HSRToolList
import HarmonyCore
import Kten

/// Publishes an App on the box (`harmony app publish`, PLUGIN_ARCHITECTURE.md,
/// The Plugins page): reads the `.hsr` here, never on the box, puts it and
/// its icon in harmonyd's file store under keys named by the package's
/// SHA-256, then writes the small description harmonyd reads, last, so
/// harmonyd never sees an App whose file is missing.
public struct AppPublisher: Sendable {
  public let box: BoxConnection
  public let console: Console

  public init(box: BoxConnection? = nil, console: Console) throws {
    self.box = try box ?? .production()
    self.console = console
  }

  /// Publishes `file` as `publisher` (nil: the publishing account's own),
  /// published by the account `publishedBy`; harmonyd refuses it unless
  /// that account is one of the publisher's members (docs/DATA.md,
  /// Publishers). The package itself never names a publisher.
  ///
  /// - Throws: When the file is not a valid `.hsr`, or a box call fails.
  public func publish(
    _ file: URL, builtIn: Bool, sections: [AppCatalogRecord.Section], publisher: String?, publishedBy: String
  ) async throws {
    let bytes = try Data(contentsOf: file)
    let package = try KtenDecoder().decode(HSRAppPackage.self, from: bytes)
    try package.validate()
    let sha256 = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    // Named by the package's hash: other bytes, even of the same version,
    // go to new keys, and nothing already published is overwritten.
    let iconKey = package.icon.map { _ in AppPublication.iconKey(app: package.id, sha256: sha256) }
    let functions = Self.functions(of: package)
    let publication = AppPublication(
      app: package.id, version: package.version, size: Int64(bytes.count), sha256: sha256,
      details: AppDetails(
        name: package.name, summary: package.summary, description: package.description,
        publisher: publisher ?? "", icon: iconKey,
        hasUI: package.ui?.phone != nil || package.ui?.desktop != nil, hasPlugin: package.plugin != nil || package.module != nil,
        hasHelper: package.helper != nil, functions: functions,
        module: package.module, coreTools: package.coreTools, hostTools: package.hostTools,
        versionControl: package.versionControl.map { VersionControlDeclaration(system: $0.system, name: $0.name) },
        groups: Self.groups(of: package), skill: package.skill, build: package.build
      ).listing(of: functions),
      sections: sections, builtIn: builtIn, publisher: publisher, publishedBy: publishedBy, functions: functions,
      file: AppPublication.fileKey(app: package.id, sha256: sha256))

    console("uploading \(package.name) \(package.version) (\(bytes.count / 1_000_000) MB)")
    try await box.run(
      try .store(at: "\(BoxScript.filesDirectory)/\(publication.fileKey)"), input: bytes, timeout: .seconds(1_800))
    if let icon = package.icon, let iconKey {
      try await box.run(try .store(at: "\(BoxScript.filesDirectory)/\(iconKey)"), input: icon, timeout: .seconds(120))
    }
    try await box.run(
      try .store(at: "\(BoxScript.dataDirectory)/apps/\(package.id).app"),
      input: try KtenEncoder().encode(publication), timeout: .seconds(120))
    console(
      "published \(package.id) \(package.version) (b\(package.build ?? "?")) as \(publisher ?? "your publisher") by \(publishedBy); "
        + "harmonyd checks the publisher and picks it up within a minute")
  }

  /// Makes the published App `app` built in or not, without uploading it
  /// again: rewrites only `builtIn` in its description. Made ordinary, it
  /// leaves every account that only had it built in; people install it
  /// themselves (PLUGIN_ARCHITECTURE.md, Every device holds only its
  /// installed Apps).
  ///
  /// - Throws: When the App is not published, or a box call fails.
  public func setBuiltIn(_ builtIn: Bool, app: String) async throws {
    let encoded = try await box.run(try .readAppDescription(app), timeout: .seconds(60)).text
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let bytes = Data(base64Encoded: encoded) else {
      throw AppPublisherError.unreadableDescription(app)
    }
    var publication = try KtenDecoder().decode(AppPublication.self, from: bytes)
    guard publication.builtIn != builtIn else {
      console("\(app) is already \(builtIn ? "built in" : "not built in")")
      return
    }
    publication.builtIn = builtIn
    try await box.run(
      try .store(at: "\(BoxScript.dataDirectory)/apps/\(app).app"),
      input: try KtenEncoder().encode(publication), timeout: .seconds(120))
    console(
      "\(app) is now \(builtIn ? "built in: every account gets it" : "not built in: accounts that only had it built in lose it")"
        + "; harmonyd applies it within a minute")
  }

  /// The App's functions for its page and the Work prompt: its script
  /// interface's (PLUGIN_ARCHITECTURE.md, Script interfaces), or the base
  /// runtime's tool list for the HSR App, whose functions are the
  /// runtime's own. None for an App without either.
  static func functions(of package: HSRAppPackage) -> [AppDetails.Function] {
    if let interface = package.scriptInterface {
      return interface.functions.map { function in
        AppDetails.Function(
          name: function.qualifiedName, header: function.header, description: function.description,
          access: access(of: function.qualifiedName),
          group: function.group.flatMap { name in interface.groups.first { $0.name == name } }?.qualifiedName(in: interface))
      }
    }
    guard package.module == "HSR" else { return [] }
    return HSRToolList.all.filter { $0.plugin == "HSR" }.map {
      AppDetails.Function(name: $0.name, header: $0.header, description: $0.description, access: access(of: $0.name))
    }
  }

  /// The groups of the App's script interface; nil without any.
  static func groups(of package: HSRAppPackage) -> [AppDetails.Group]? {
    guard let interface = package.scriptInterface, !interface.groups.isEmpty else { return nil }
    return interface.groups.map {
      AppDetails.Group(name: $0.qualifiedName(in: interface), module: $0.module(in: interface), summary: $0.summary)
    }
  }

  /// `read` for functions that only look (list, read, status, …), else `write`.
  private static func access(of name: String) -> String {
    let verb = name.split(separator: ".").last.map(String.init) ?? name
    let reading = [
      "read", "list", "search", "describe", "status", "diff", "changesets", "review", "rooms", "show", "exists",
      "load", "direct",
    ]
    return reading.contains(where: { verb.lowercased().hasPrefix($0.lowercased()) }) ? "read" : "write"
  }
}
