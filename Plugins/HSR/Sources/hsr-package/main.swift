import Foundation
import HSRAppPackage
import Kten

/// `hsr-package`: writes an App's `.hsr` file from its modules
/// (PLUGIN_ARCHITECTURE.md, The `.hsr` file).
///
///     hsr-package --id alight --name Alight --version 26.10.4 \
///       --summary "Read and manage pages" --description Alight.md \
///       --developer Sunday [--icon Alight.png] \
///       [--plugin AlightHSR.wasm] [--helper AlightHelper.wasm] \
///       [--ui-phone AlightPhone.wasm] [--ui-desktop AlightDesktop.wasm] \
///       [--skill Alight.md] [--module HSRAlight] \
///       [--core-tools Alight.pages.list,Alight.pages.create] --output Alight.hsr
enum PackageCommand {
  static func run(_ arguments: [String]) throws {
    var options: [String: String] = [:]
    var index = 0
    while index < arguments.count {
      let name = arguments[index]
      guard name.hasPrefix("--"), index + 1 < arguments.count else { throw PackageCommandError.usage(name) }
      options[String(name.dropFirst(2))] = arguments[index + 1]
      index += 2
    }
    func required(_ name: String) throws -> String {
      guard let value = options[name], !value.isEmpty else { throw PackageCommandError.missing(name) }
      return value
    }
    func module(_ name: String) throws -> Data? {
      try options[name].map { try Data(contentsOf: URL(filePath: $0)) }
    }
    let phone = try module("ui-phone")
    let desktop = try module("ui-desktop")
    let package = HSRAppPackage(
      id: try required("id"), name: try required("name"), version: try required("version"),
      summary: try required("summary"),
      description: try String(contentsOf: URL(filePath: try required("description")), encoding: .utf8),
      developer: try required("developer"), icon: try module("icon"),
      ui: phone == nil && desktop == nil ? nil : .init(phone: phone, desktop: desktop),
      plugin: try module("plugin"), helper: try module("helper"),
      skill: try options["skill"].map { try String(contentsOf: URL(filePath: $0), encoding: .utf8) },
      module: options["module"],
      coreTools: options["core-tools"].map { $0.split(separator: ",").map(String.init) })
    try package.validate()
    let output = URL(filePath: try required("output"))
    guard output.pathExtension == HSRAppPackage.fileExtension else { throw PackageCommandError.extensionNeeded(output.path) }
    try KtenEncoder().encode(package).write(to: output, options: .atomic)
    print("\(output.lastPathComponent): \(package.id) \(package.version)")
  }
}

/// A command line `hsr-package` cannot use.
enum PackageCommandError: Error, CustomStringConvertible {
  case usage(String)
  case missing(String)
  case extensionNeeded(String)

  var description: String {
    switch self {
    case .usage(let name): "Expected --<option> <value>, got \(name)."
    case .missing(let name): "--\(name) is required."
    case .extensionNeeded(let path): "\(path) must end in .hsr."
    }
  }
}

do {
  try PackageCommand.run(Array(CommandLine.arguments.dropFirst()))
} catch {
  FileHandle.standardError.write(Data("hsr-package: \(error)\n".utf8))
  exit(1)
}
