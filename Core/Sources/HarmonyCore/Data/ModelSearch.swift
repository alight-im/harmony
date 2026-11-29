/// One model an agent can choose: `provider/model`, its name, and the
/// efforts it takes (docs/DATA.md, Sub-agents, Listing models).
public struct ModelChoice: Codable, Sendable, Equatable {
  /// `provider/model`, as `HSR.agents.spawn` takes it.
  public var id: String
  public var name: String
  /// The efforts it takes; empty when it takes none.
  public var efforts: [String]

  public init(id: String, name: String, efforts: [String]) {
    self.id = id
    self.name = name
    self.efforts = efforts
  }

  /// Every model of the available `providers`, in their order.
  public static func all(in providers: [ProviderRecord]) -> [ModelChoice] {
    providers.filter(\.available).flatMap { provider in
      provider.models.map { model in
        ModelChoice(id: "\(provider.provider)/\(model.model)", name: model.displayName, efforts: model.reasoningEfforts)
      }
    }
  }
}

/// Finds models by what a person calls them, so "luna 6" finds
/// `Luna-6.0` without the exact string, and keeps lists short: a model's
/// list of models costs tokens.
public enum ModelSearch {
  /// The most models a list answers; narrower ones come from a search.
  public static let listLimit = 12

  /// The models matching `query`, best first, at most ``listLimit``; with
  /// no query, the first ``listLimit``.
  ///
  /// The query's words, split also between letters and digits ("luna6" is
  /// "luna" and "6"), are looked for in each model's id and name with
  /// spaces, dashes, dots and slashes taken out. Models holding every word
  /// come first, the shortest name first; when none holds them all, the
  /// ones holding the most.
  public static func find(_ query: String?, in models: [ModelChoice]) -> [ModelChoice] {
    let words = query.map(Self.words(in:)) ?? []
    guard !words.isEmpty else { return Array(models.prefix(listLimit)) }
    let scored = models.map { model -> (model: ModelChoice, hits: Int) in
      let text = squashed("\(model.id) \(model.name)")
      return (model, words.filter { text.contains($0) }.count)
    }
    let complete = scored.filter { $0.hits == words.count }.map(\.model)
    if !complete.isEmpty {
      return Array(complete.sorted { $0.name.count < $1.name.count }.prefix(listLimit))
    }
    return Array(scored.filter { $0.hits > 0 }.sorted { $0.hits > $1.hits }.map(\.model).prefix(listLimit))
  }

  /// The model `query` names: an exact id, or else the best match.
  public static func resolve(_ query: String, in models: [ModelChoice]) -> ModelChoice? {
    models.first { $0.id == query } ?? find(query, in: models).first
  }

  /// `text` lowercased with only letters and digits kept.
  static func squashed(_ text: String) -> String {
    String(text.lowercased().filter { $0.isLetter || $0.isNumber })
  }

  /// The words of `query`: runs of letters or of digits, lowercased.
  static func words(in query: String) -> [String] {
    var words: [String] = []
    var current = ""
    var currentIsDigit = false
    for character in query.lowercased() {
      guard character.isLetter || character.isNumber else {
        if !current.isEmpty { words.append(current) }
        current = ""
        continue
      }
      let isDigit = character.isNumber
      if !current.isEmpty, isDigit != currentIsDigit {
        words.append(current)
        current = ""
      }
      current.append(character)
      currentIsDigit = isDigit
    }
    if !current.isEmpty { words.append(current) }
    return words
  }
}
