import Foundation
import HarmonyCore

/// The models of one vendor, for the "More Models" list.
struct ModelGroup: Identifiable, Equatable {
  /// One model and the provider that serves it.
  struct Entry: Identifiable, Equatable {
    let provider: String
    let model: CatalogModel
    var id: String { "\(provider):\(model.model)" }
    var route: ModelRoute { ModelRoute(provider: provider, model: model.model) }
  }

  /// The vendor's name: the catalog's namespace, or "Other".
  let label: String
  let entries: [Entry]

  var id: String { label }
  /// The light and dark icon strings of the first model that has them.
  var icon: (light: String?, dark: String?) {
    let model = entries.lazy.map(\.model).first { $0.iconLight != nil || $0.iconDark != nil }
    return (model?.iconLight, model?.iconDark)
  }

  static func == (lhs: ModelGroup, rhs: ModelGroup) -> Bool { lhs.label == rhs.label && lhs.entries == rhs.entries }

  /// Groups the models of the available providers by namespace, in the order
  /// the catalog lists them. A model two providers serve shows once, from the first.
  static func make(from providers: [ProviderRecord]) -> [ModelGroup] {
    var labels: [String] = []
    var entries: [String: [Entry]] = [:]
    for provider in providers where provider.available {
      for model in provider.models {
        let label = model.namespace ?? "Other"
        if entries[label] == nil { labels.append(label) }
        if entries[label]?.contains(where: { $0.model.displayName == model.displayName }) == true { continue }
        entries[label, default: []].append(Entry(provider: provider.provider, model: model))
      }
    }
    return labels.map { ModelGroup(label: $0, entries: entries[$0] ?? []) }
  }

  /// The groups whose name or any model matches `query`; all of them for an empty query.
  static func filter(_ groups: [ModelGroup], matching query: String) -> [ModelGroup] {
    let search = SearchQuery(query)
    guard !search.isEmpty else { return groups }
    return groups.filter { group in
      search.matches(group.label) || group.entries.contains { $0.matches(query) }
    }
  }
}

extension ModelGroup.Entry {
  /// Whether the model's name or id matches `query` as a ``SearchQuery``.
  func matches(_ query: String) -> Bool {
    SearchQuery(query).matches(model.displayName, model.model)
  }
}
