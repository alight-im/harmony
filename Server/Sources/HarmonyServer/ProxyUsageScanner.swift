import AI
import Foundation

/// Reads the token usage out of a model provider's response while the model
/// proxy streams it through unchanged (docs/USAGE.md, Attribution).
///
/// Anthropic's Messages API reports usage in `message_start` and
/// `message_delta` events, or in a whole response's `usage`; OpenAI's
/// Responses API in `response.completed`, or in a whole response's `usage`.
/// Both are the providers' own JSON wire formats.
struct ProxyUsageScanner {
  /// The most of a whole (not streamed) response body kept for reading its usage.
  static let bodyLimit = 8 << 20

  private let eventStream: Bool
  private var pending = Data()
  private var usage = Usage()
  private var found = false
  /// Why the last part that should have been JSON could not be read, if one could not.
  private(set) var unreadable: String?

  /// - Parameter eventStream: Whether the response is server-sent events
  ///   (`text/event-stream`) rather than one JSON document.
  init(eventStream: Bool) {
    self.eventStream = eventStream
  }

  /// Reads `chunk`, the next bytes of the response body.
  mutating func consume(_ chunk: Data) {
    guard eventStream else {
      if pending.count + chunk.count <= Self.bodyLimit { pending.append(chunk) }
      return
    }
    pending.append(chunk)
    while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
      let line = pending[pending.startIndex..<newline]
      read(line: Data(line))
      pending.removeSubrange(pending.startIndex...newline)
    }
  }

  /// The usage the response reported, once its body ended; nil when it reported none.
  mutating func finish() -> Usage? {
    if eventStream {
      if !pending.isEmpty { read(line: pending) }
    } else if !pending.isEmpty {
      // An error page or a body past ``bodyLimit`` is not JSON: it reported no usage.
      do {
        if let document = try JSONSerialization.jsonObject(with: pending) as? [String: Any] { read(event: document) }
      } catch {
        unreadable = "\(error)"
      }
    }
    pending.removeAll()
    return found ? usage : nil
  }

  private mutating func read(line: Data) {
    guard var text = String(data: line, encoding: .utf8) else { return }
    if text.hasSuffix("\r") { text.removeLast() }
    guard text.hasPrefix("data:") else { return }
    let payload = text.dropFirst(5).trimmingCharacters(in: .whitespaces)
    guard payload != "[DONE]", let data = payload.data(using: .utf8) else { return }
    do {
      if let event = try JSONSerialization.jsonObject(with: data) as? [String: Any] { read(event: event) }
    } catch {
      unreadable = "\(error)"
    }
  }

  private mutating func read(event: [String: Any]) {
    if let fields = event["usage"] as? [String: Any] { merge(fields) }
    if let message = event["message"] as? [String: Any], let fields = message["usage"] as? [String: Any] {
      merge(fields)
    }
    if let response = event["response"] as? [String: Any], let fields = response["usage"] as? [String: Any] {
      merge(fields)
    }
  }

  /// Takes each figure's largest report: Anthropic's later events repeat
  /// the input figures and carry the running output count.
  private mutating func merge(_ fields: [String: Any]) {
    found = true
    func number(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue }
    func larger(_ current: Int?, _ reported: Int?) -> Int? {
      guard let reported else { return current }
      return max(current ?? 0, reported)
    }
    usage.inputTokens = larger(usage.inputTokens, number(fields["input_tokens"]))
    usage.cacheReadTokens = larger(usage.cacheReadTokens, number(fields["cache_read_input_tokens"]))
    usage.cacheWriteTokens = larger(usage.cacheWriteTokens, number(fields["cache_creation_input_tokens"]))
    if let details = fields["input_tokens_details"] as? [String: Any] {
      usage.cacheReadTokens = larger(usage.cacheReadTokens, number(details["cached_tokens"]))
    }
    usage.outputTokens = larger(usage.outputTokens, number(fields["output_tokens"]))
    if let details = fields["output_tokens_details"] as? [String: Any] {
      usage.reasoningTokens = larger(usage.reasoningTokens, number(details["reasoning_tokens"]))
    }
  }
}
