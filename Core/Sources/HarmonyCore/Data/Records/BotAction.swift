/// An action the Chat Bot's thread offers as a card: the app opens the
/// matching sheet when the person taps it. The Bot offers one with its
/// `offer_action` tool; the app also shows some by its own rules, such as
/// customizing the Bot after its greeting. The list is fixed: the Bot cannot
/// invent an action.
public enum BotAction: String, CaseIterable, Codable, Sendable, Identifiable {
  /// Rename the Bot.
  case customize
  /// The Bot's tasks and their results.
  case tasks

  /// The name of the Bot's tool that offers an action.
  public static let offerTool = "offer_action"

  public var id: String { rawValue }

  /// The card's default label.
  public var title: String {
    switch self {
    case .customize: "Customize your Bot"
    case .tasks: "See my tasks"
    }
  }

  /// The card's SF Symbol.
  public var symbol: String {
    switch self {
    case .customize: "person.crop.circle"
    case .tasks: "list.bullet"
    }
  }
}
