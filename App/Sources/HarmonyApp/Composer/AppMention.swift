import HarmonyCore
import HarmonyClient
/// An `@App` mention being typed in the composer (docs/PLUGINS.md, App UIs
/// in chats): the `@` word at the end of the draft, and what a picked App
/// becomes in the message.
enum AppMention {
  /// What follows the `@` of the draft's last word, when that word starts
  /// with `@` (empty just after typing it); nil otherwise.
  static func query(in text: String) -> String? {
    guard let at = text.lastIndex(of: "@") else { return nil }
    if at > text.startIndex, !text[text.index(before: at)].isWhitespace { return nil }
    let word = text[text.index(after: at)...]
    guard !word.contains(where: \.isWhitespace) else { return nil }
    return String(word)
  }

  /// The draft with its trailing `@` word taken out.
  static func removingQuery(from text: String) -> String {
    guard query(in: text) != nil, let at = text.lastIndex(of: "@") else { return text }
    return String(text[..<at])
  }

  /// The text a message sends for `draft` with `apps` mentioned: each as
  /// `@Name`, before what the person wrote.
  static func message(_ draft: String, mentioning apps: [Plugin]) -> String {
    guard !apps.isEmpty else { return draft }
    let names = apps.map { "@\($0.name)" }.joined(separator: " ")
    return draft.isEmpty ? names : "\(names) \(draft)"
  }

  /// The installed Apps whose name matches `query`, those it starts first,
  /// leaving out the ones already mentioned.
  static func matches(_ query: String, in apps: [Plugin], excluding mentioned: [Plugin]) -> [Plugin] {
    let query = query.lowercased()
    let candidates = apps.filter { app in !mentioned.contains { $0.id == app.id } }
    let starting = candidates.filter { query.isEmpty || $0.name.lowercased().hasPrefix(query) }
    let containing = candidates.filter {
      !query.isEmpty && !$0.name.lowercased().hasPrefix(query) && $0.name.lowercased().contains(query)
    }
    return Array((starting + containing).prefix(6))
  }
}
