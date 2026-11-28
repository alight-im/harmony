import Foundation

/// botocore's `waiters-2.json`: conditions the CLI's `wait` commands poll for.
struct BotocoreWaiters: Decodable, Sendable {
  struct Waiter: Decodable, Sendable {
    var operation: String
    var delay: Int
    var maxAttempts: Int
    var description: String?
  }

  var waiters: [String: Waiter]
}
