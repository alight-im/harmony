#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRToolList

/// What tool discovery answers on this computer (PLUGIN_ARCHITECTURE.md,
/// Tool discovery): the base runtime's functions, from the tool list, and
/// the functions and groups of the installed Apps' script interfaces, so a
/// script only ever finds what this computer's Apps provide.
struct HSRToolCatalog: Sendable {
  let installed: [HSRInstalledApps.Interface]

  init(installed: [HSRInstalledApps.Interface]) {
    self.installed = installed
  }

  /// Answers a `tools.*` operation for its arguments.
  func answer(_ operation: String, _ arguments: [String]) throws -> Data {
    switch operation {
    case "tools.search": return try JSONEncoder().encode(search(arguments.first ?? ""))
    case "tools.describe": return try JSONEncoder().encode(arguments.compactMap(describe))
    case "tools.load": return try JSONEncoder().encode(arguments.flatMap(load))
    case "tools.app": return try JSONEncoder().encode(try app(arguments.first ?? ""))
    default: throw HSRCapabilityError.unsupportedOperation(plugin: "HSR", operation: operation)
    }
  }

  /// The functions and groups whose name or description holds every word of
  /// `query`, ignoring case: groups first, then functions, the first
  /// ``HSRToolSearchAnswer/limit``.
  func search(_ query: String) -> HSRToolSearchAnswer {
    let words = query.lowercased().split(separator: " ").map(String.init)
    guard !words.isEmpty else { return HSRToolSearchAnswer(tools: [], total: 0) }
    func matches(_ text: String) -> Bool {
      let lowered = text.lowercased()
      return words.allSatisfy(lowered.contains)
    }
    var groups: [HSRToolInfo] = []
    var functions: [HSRToolInfo] = HSRToolList.search(query).map(Self.info)
    for app in installed {
      for group in app.interface.groups where matches(group.qualifiedName(in: app.interface) + " " + group.summary) {
        groups.append(info(group, in: app.interface))
      }
      for function in app.interface.functions where matches(function.qualifiedName + " " + function.description) {
        functions.append(info(function, in: app.interface))
      }
    }
    // Search lists candidates; their types come when one is loaded or described.
    let all = (groups + functions).map { tool in
      var listed = tool
      listed.types = nil
      return listed
    }
    return HSRToolSearchAnswer(tools: Array(all.prefix(HSRToolSearchAnswer.limit)), total: all.count)
  }

  /// The function or group a script names `name`.
  func describe(_ name: String) -> HSRToolInfo? {
    if let tool = HSRToolList.tool(named: name) { return Self.info(tool) }
    for app in installed {
      if let group = app.interface.group(named: name) { return info(group, in: app.interface) }
      if let function = app.interface.functions.first(where: { $0.qualifiedName == name }) {
        return info(function, in: app.interface)
      }
    }
    return nil
  }

  /// What loading `name` brings in: the function, or every function of the
  /// group, each marked with the group.
  func load(_ name: String) -> [HSRToolInfo] {
    for app in installed {
      guard let group = app.interface.group(named: name) else { continue }
      return app.interface.functions(in: group.name).map { function in
        var tool = info(function, in: app.interface)
        tool.group = name
        // A whole group loads as headers; describing one shows its types.
        tool.types = nil
        return tool
      }
    }
    return describe(name).map { [$0] } ?? []
  }

  /// The App `id`'s ungrouped functions and its groups; `hsr` is the base
  /// runtime's.
  func app(_ id: String) throws -> [HSRToolInfo] {
    if id == "hsr" { return HSRToolList.all.filter { $0.plugin == "HSR" }.map(Self.info) }
    guard let app = installed.first(where: { $0.app == id }) else { throw HSRCapabilityError.appNotEnabled(id) }
    return app.interface.functions(in: nil).map { info($0, in: app.interface) }
      + app.interface.groups.map { info($0, in: app.interface) }
  }

  private static func info(_ tool: HSRTool) -> HSRToolInfo {
    HSRToolInfo(name: tool.name, plugin: tool.plugin, header: tool.header, description: tool.description)
  }

  private func info(_ function: HSRScriptInterface.Function, in interface: HSRScriptInterface) -> HSRToolInfo {
    let module = function.group.map { interface.module + $0 } ?? interface.module
    let types = interface.typeDeclarations(for: function)
    return HSRToolInfo(
      name: function.qualifiedName, plugin: module, header: function.header, description: function.description,
      types: types.isEmpty ? nil : types)
  }

  private func info(_ group: HSRScriptInterface.Group, in interface: HSRScriptInterface) -> HSRToolInfo {
    HSRToolInfo(
      name: group.qualifiedName(in: interface), plugin: group.module(in: interface), header: "",
      description: group.summary, functions: interface.functions(in: group.name).count)
  }
}
#endif
