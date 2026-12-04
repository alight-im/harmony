import KwiftDB

/// Creates a chat full of long messages, to try scrolling and the composer
/// on real, synced data (docs/DATA.md, Test chats).
///
/// It is an ordinary conversation of the caller's from then on: it can be
/// written in and deleted like any other. No model is asked for its text.
public enum TestChatMutations {
  /// How many messages it has, half of them the person's.
  public static let count = 50

  static let create = MutationFunction(name: HarmonyMutationName.testChatCreate.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ConversationTarget.self, from: arguments)
    try Check.id(target.conversation, "conversation")
    let rows = HarmonyRows(run)
    let key = ConversationRecord.Key(owner: owner, conversation: target.conversation)
    guard try await rows.find(key) == nil else { throw FunctionFailure.refused("the conversation exists") }
    let start = target.at - Int64(count) * 60_000
    for number in 1...count {
      let at = start + Int64(number) * 60_000
      let asks = number % 2 == 1
      try await rows.save(MessageRecord(
        owner: owner, conversation: target.conversation, message: id(number, in: target.conversation),
        parent: number == 1 ? nil : id(number - 1, in: target.conversation), role: asks ? .user : .assistant,
        text: asks ? question(number) : answer(number), state: .sent, created: at, updated: at))
    }
    try await rows.save(ConversationRecord(
      owner: owner, conversation: target.conversation, title: "Test chat", lastReply: target.at,
      activeLeaf: id(count, in: target.conversation), created: start, updated: target.at))
    return .bool(true)
  }

  private static func id(_ number: Int, in conversation: String) -> String { "\(conversation)-\(number)" }

  // Numbered, so a jump while scrolling shows.
  private static func question(_ number: Int) -> String {
    "Message \(number) of \(count). " + paragraphs(from: number, count: 2)
  }

  private static func answer(_ number: Int) -> String {
    "**Message \(number) of \(count)**\n\n" + body(number)
  }

  /// Long text whose shape changes from one message to the next, so no two
  /// rows next to each other have the same height.
  private static func body(_ seed: Int) -> String {
    let blocks = [list, code, table, quote]
    return [
      paragraphs(from: seed, count: 2 + seed % 3),
      blocks[(seed / 2) % blocks.count],
      paragraphs(from: seed + 2, count: 1 + seed % 2),
    ].joined(separator: "\n\n")
  }

  private static func paragraphs(from start: Int, count: Int) -> String {
    (0..<count).map { prose[(start + $0) % prose.count] }.joined(separator: "\n\n")
  }

  private static let prose = [
    "The harbour wakes before the town does. By five the first boats are already out past the wall, their lights drawing a loose line on the water, and the only sounds on the quay are ropes, gulls and somebody's radio. Nobody talks much at that hour. There is ice to shovel and there are nets to check, and the weather has the last word on everything else.",
    "What makes an old map worth reading is rarely its accuracy. It is what the person drawing it thought was worth the ink: a well, a bad bend in the road, a tree everyone used to meet under. The coastline may be off by miles, but the well is exactly where it should be, because somebody was once thirsty there.",
    "Bread is mostly waiting. The mixing takes ten minutes and the baking less than an hour, and in between the dough does the work on its own while you get on with your day. If the kitchen is cold it takes longer, and that is fine, since a slow rise tastes better than a quick one. The one real mistake is to be in a hurry.",
    "A long train journey has a middle that belongs to nobody. The place you left has stopped mattering and the place you are going has not started yet, and for a few hours you are only someone at a window. Fields go by, then a river, then the backs of houses with their washing out, and none of it asks anything of you.",
    "The library kept its oldest books in the basement, not to hide them but because the floor upstairs would not hold the weight. You signed a card, went down two flights, and waited at a wooden table until someone brought what you had asked for. It was slow, and people complained, and most of them stayed all afternoon.",
    "Gardens teach you to plan for a person you have not met yet, which is yourself in three years. You plant the pear tree knowing it will do nothing for a while. You put the tall things at the back even though today they are smaller than everything else. Then one spring you look up and it has all quietly happened.",
    "There is a kind of repair that leaves a thing better than new. The chair gets a stronger joint than the one that failed, the coat gets a lining it never had. You can see where the work was done, and that is part of the point: someone thought it was worth keeping, and took the time to say so.",
  ]

  private static let list = """
    - **First**, check what the weather is doing, and then check it again
    - **Second**, pack less than you think you need:
      - one warm layer
      - something to read
    - **Third**, tell someone where you are going and when you expect to be back
    - **Last**, leave early enough that being slow is not a problem
    """

  private static let code = """
    ```swift
    struct Tide {
      var height: Double
      var isRising: Bool

      func height(after hours: Double) -> Double {
        let phase = (isRising ? 0 : Double.pi) + hours / 12.4 * 2 * .pi
        return height + sin(phase) * 1.8 // a line long enough to scroll sideways on a phone
      }
    }
    ```
    """

  private static let table = """
    | Stop | Arrives | Leaves | Platform |
    |---|---|---|---|
    | Harbour | 08:10 | 08:14 | 2 |
    | Old Mill | 08:52 | 08:53 | 1 |
    | Northgate | 09:37 | 09:45 | 4 |
    | Lakeside | 10:20 | 10:21 | 1 |
    """

  private static let quote = """
    > Go slowly the first time, so that you can go quickly afterwards.

    1. Read it once without stopping.
    2. Read it again with a pencil.
    3. Put it away until tomorrow.
    """
}
