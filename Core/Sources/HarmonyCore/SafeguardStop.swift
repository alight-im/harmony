import Foundation

/// A reply a provider's safeguards stopped: which model, why, and what the
/// person can do. A conversation keeps it, so every device can say so.
public struct SafeguardStop: Codable, Sendable, Equatable {
  /// The name of the model whose safeguards stopped it.
  public var model: String
  /// The policy area as the provider names it; nil when it named none.
  public var category: String?
  /// The provider's own words on why; nil when it gave none.
  public var explanation: String?

  public init(model: String, category: String? = nil, explanation: String? = nil) {
    self.model = model
    self.category = category
    let words = explanation?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.explanation = words?.isEmpty == true ? nil : words
  }

  /// Whether another model may answer the same message. A request for the
  /// model's reasoning is refused whichever model is asked.
  public var allowsAnotherModel: Bool { category != "reasoning_extraction" }

  /// What happened and why.
  public var reason: String {
    let about = Self.subjects[category ?? ""].map { " because of \($0)" } ?? ""
    return "\(model)'s safeguards stopped this reply\(about)."
  }

  /// All of it in one text, for places with no buttons.
  public var text: String {
    [
      reason, explanation ?? "",
      allowsAnotherModel
        ? "Harmless messages can be stopped too. Choose another model or reword it, then send it again."
        : "Reword your message and send it again.",
    ].filter { !$0.isEmpty }.joined(separator: " ")
  }

  /// The policy areas providers name, in words. One not here is left out.
  private static let subjects = [
    "cyber": "what it says about cybersecurity",
    "cryptanalysis": "what it says about breaking encryption",
    "bio": "what it says about biology",
    "frontier_llm": "what it says about developing AI models",
    "general_harms": "something that could cause harm",
    "reasoning_extraction": "a request for the model's private reasoning",
  ]
}
