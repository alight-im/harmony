import HarmonyClient
import HarmonyCore

extension ModelCatalogModel {
  /// The catalog's name for `route`, or a prettified model id until the
  /// catalog loads (or when it lacks the model, as with a server-picked fallback).
  func prettyName(for route: ModelRoute) -> String {
    model(for: route)?.displayName ?? Self.prettyModelName(route.model)
  }

  /// Turns a model id like `claude-opus-4-8` into "Claude Opus 4.8".
  static func prettyModelName(_ modelId: String) -> String {
    let bare = modelId.contains(":") ? String(modelId.split(separator: ":").last ?? "") : modelId
    var out: [String] = []
    var version: [String] = []
    for word in bare.split(separator: "-").map(String.init) {
      if word.allSatisfy(\.isNumber) {
        version.append(word)
      } else {
        if !version.isEmpty {
          out.append(version.joined(separator: "."))
          version = []
        }
        out.append(word.prefix(1).uppercased() + word.dropFirst())
      }
    }
    if !version.isEmpty { out.append(version.joined(separator: ".")) }
    return out.joined(separator: " ")
  }
}
