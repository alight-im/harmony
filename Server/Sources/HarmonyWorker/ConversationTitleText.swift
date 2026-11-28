/// Cleans a title model's answer into a conversation title, as V1 did.
enum ConversationTitleText {
  /// The longest title kept whole; a longer one is cut to `cutLength`.
  static let longest = 100
  static let cutLength = 80

  /// The answer's first line without quotes, markdown marks or a final
  /// period; nil when nothing is left or it reads like a moderation verdict
  /// (a router can land on a moderation model, which answers "User Safety:
  /// safe" instead of a title).
  static func cleaned(_ answer: String) -> String? {
    let line = answer.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    let leading: Set<Character> = [" ", "\t", "\"", "'", "*", "#"]
    let trailing: Set<Character> = [" ", "\t", "\"", "'", "*", "."]
    var title = Substring(line)
    while let first = title.first, leading.contains(first) { title = title.dropFirst() }
    // A model that labels its answer ("Title: Verifying Email") keeps only
    // the title itself.
    if title.lowercased().hasPrefix("title:") {
      title = title.dropFirst("title:".count)
      while let first = title.first, leading.contains(first) { title = title.dropFirst() }
    }
    while let last = title.last, trailing.contains(last) { title = title.dropLast() }
    guard !title.isEmpty, !looksLikeVerdict(String(title)) else { return nil }
    return title.count > longest ? String(title.prefix(cutLength)) + "..." : String(title)
  }

  static func looksLikeVerdict(_ title: String) -> Bool {
    let lowered = title.lowercased()
    return lowered.contains("safety") || lowered == "safe" || lowered == "unsafe" || lowered.hasPrefix("safe")
      || lowered.contains(": safe") || lowered.contains(": unsafe")
  }
}
