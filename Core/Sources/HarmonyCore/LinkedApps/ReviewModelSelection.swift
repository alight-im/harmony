/// Chooses a review's models (docs/LINKED_APPS.md, Choosing models).
///
/// What the person picked by hand is used as it is. Any part they did not
/// pick is chosen from the models their Harmony can run, by the catalog's
/// qualities: the best code reviewer reads the change, and the final review
/// goes to the best code reviewer too, or to the strongest reasoner when the
/// change is security-sensitive. The model that wrote the change is passed
/// over whenever another can do the part.
public enum ReviewModelSelection {
  /// A model Harmony can run for the person, with its ratings.
  public struct Candidate: Sendable, Equatable {
    public var route: ModelRoute
    public var name: String
    public var efforts: [String]
    public var qualities: ModelQualities

    public init(route: ModelRoute, name: String, efforts: [String], qualities: ModelQualities) {
      self.route = route
      self.name = name
      self.efforts = efforts
      self.qualities = qualities
    }
  }

  /// What a review runs with, and how each part was chosen.
  public struct Selection: Sendable, Equatable {
    public var reviewers: [ReviewerChoice]
    public var final: ReviewerChoice
  }

  /// Every rated model of the providers Harmony can use, newest first as
  /// the catalog lists them.
  public static func candidates(in providers: [ProviderRecord]) -> [Candidate] {
    providers.filter(\.available).flatMap { provider in
      provider.models.compactMap { model in
        model.qualities.map {
          Candidate(
            route: ModelRoute(provider: provider.provider, model: model.model), name: model.displayName,
            efforts: model.reasoningEfforts, qualities: $0)
        }
      }
    }
  }

  /// - Parameters:
  ///   - writer: The model that wrote the change, as the push recorded it;
  ///     nil when a person wrote it or nothing was recorded.
  ///   - sensitive: Whether the change is security-sensitive.
  ///   - avoidWriter: The person's choice for Cairn's `avoidAuthor` option.
  /// - Returns: nil when a part has no pick and no rated model can do it.
  public static func choose(
    from candidates: [Candidate], reviewers picked: [ReviewerChoice]?, final pickedFinal: ReviewerChoice?,
    writer: String?, sensitive: Bool, avoidWriter: Bool = true
  ) -> Selection? {
    let able = candidates.filter(\.qualities.usesTools)
    let pool = able.isEmpty ? candidates : able
    let others = pool.filter { !(avoidWriter && wrote(writer, $0)) }
    let eligible = others.isEmpty ? pool : others
    let reviewer = best(in: eligible) { $0.codeReview }
    let judge = best(in: eligible) { sensitive ? $0.reasoning : $0.codeReview }
    let reviewers = picked.flatMap { $0.isEmpty ? nil : $0 } ?? reviewer.map { [ReviewerChoice(model: $0.route)] }
    let final = pickedFinal ?? judge.map { ReviewerChoice(model: $0.route, thinking: $0.efforts.last) }
    guard let reviewers, let final else { return nil }
    return Selection(reviewers: reviewers, final: final)
  }

  /// The highest rated; the catalog's order (newest first) settles a tie.
  private static func best(in candidates: [Candidate], by rating: (ModelQualities) -> Int) -> Candidate? {
    var best: Candidate?
    for candidate in candidates where best.map({ rating(candidate.qualities) > rating($0.qualities) }) != false {
      best = candidate
    }
    return best
  }

  /// Whether `candidate` is the model a push named as the writer. Pushes
  /// name models loosely (`claude-opus-5-6`, `Claude Opus 5.6`), so both
  /// are reduced to letters and digits and compared.
  static func wrote(_ writer: String?, _ candidate: Candidate) -> Bool {
    guard let writer else { return false }
    let named = ModelSearch.squashed(writer)
    guard !named.isEmpty else { return false }
    let id = ModelSearch.squashed(candidate.route.model)
    let name = ModelSearch.squashed(candidate.name)
    return named == id || named == name || (id.count >= 6 && named.hasSuffix(id)) || (name.count >= 6 && named.hasSuffix(name))
  }
}
