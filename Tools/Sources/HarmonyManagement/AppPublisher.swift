import Crypto
import Foundation
import HSRAppPackage
import HSRToolList
import HarmonyCore
import Kten

/// Publishes an App on the box (`harmony app publish`, PLUGIN_ARCHITECTURE.md,
/// The Plugins page): reads the `.hsr` here, never on the box, puts it and
/// its icon in harmonyd's file store, then writes the small description
/// harmonyd reads, last, so harmonyd never sees an App whose file is
/// missing.
public struct AppPublisher: Sendable {
  public let box: BoxConnection
  public let console: Console

  public init(box: BoxConnection? = nil, console: Console) throws {
    self.box = try box ?? .production()
    self.console = console
  }

  /// Publishes `file`.
  ///
  /// - Throws: When the file is not a valid `.hsr`, or a box call fails.
  public func publish(_ file: URL, builtIn: Bool, sections: [AppCatalogRecord.Section]) async throws {
    let bytes = try Data(contentsOf: file)
    let package = try KtenDecoder().decode(HSRAppPackage.self, from: bytes)
    try package.validate()
    let sha256 = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    let iconKey = package.icon.map { _ in AppPublication.iconKey(app: package.id, version: package.version) }
    let publication = AppPublication(
      app: package.id, version: package.version, size: Int64(bytes.count), sha256: sha256,
      details: AppDetails(
        name: package.name, summary: package.summary, description: package.description,
        publisher: package.publisher, icon: iconKey,
        hasUI: package.ui?.phone != nil || package.ui?.desktop != nil, hasPlugin: package.plugin != nil || package.module != nil,
        hasHelper: package.helper != nil, functions: Self.functions(of: package.module),
        module: package.module, coreTools: package.coreTools,
        versionControl: package.versionControl.map { VersionControlDeclaration(system: $0.system, name: $0.name) }),
      sections: sections, builtIn: builtIn)

    console("uploading \(package.name) \(package.version) (\(bytes.count / 1_000_000) MB)")
    try await box.run(
      try .store(at: "\(BoxScript.filesDirectory)/\(publication.fileKey)"), input: bytes, timeout: .seconds(1_800))
    if let icon = package.icon, let iconKey {
      try await box.run(try .store(at: "\(BoxScript.filesDirectory)/\(iconKey)"), input: icon, timeout: .seconds(120))
    }
    try await box.run(
      try .store(at: "\(BoxScript.dataDirectory)/apps/\(package.id).app"),
      input: try KtenEncoder().encode(publication), timeout: .seconds(120))
    console("published \(package.id) \(package.version); harmonyd picks it up within a minute")
  }

  /// The functions of the script module `module` from the tool list, for the
  /// App page's Functions; none without a module.
  static func functions(of module: String?) -> [AppDetails.Function] {
    guard let module else { return [] }
    return HSRToolList.all.filter { $0.plugin == module }.map {
      AppDetails.Function(
        name: $0.name, header: $0.header, description: $0.description, access: access(of: $0.name))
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
