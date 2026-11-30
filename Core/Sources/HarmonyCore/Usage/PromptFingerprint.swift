import AI
import Foundation
import Kten

/// The parts of a model request a prompt cache matches on, each reduced to a
/// 64-bit FNV-1a hash of its Kten encoding (docs/USAGE.md, Cache diagnosis).
///
/// Providers cache a prompt's prefix in this order: tools, system text,
/// messages, and settings such as the reasoning effort and the cache
/// lifetime change what is cached too. Comparing two requests' fingerprints
/// tells which part changed first, and so why the later one could not read
/// the earlier one's cache — the comparison Claude Code makes before it
/// reports a prompt cache break.
public struct PromptFingerprint: Sendable, Equatable {
  /// The whole tool list.
  public var tools: UInt64
  /// Each tool's definition, by name.
  public var toolHashes: [String: UInt64]
  public var system: UInt64
  public var systemCharacters: Int
  /// The reasoning effort and the cache lifetime and breakpoints, which
  /// change what the provider caches.
  public var settings: UInt64
  /// One hash per message, in order.
  public var messages: [UInt64]
  /// Each message's content blocks.
  public var blocks: [Int]

  public init(
    tools: UInt64, toolHashes: [String: UInt64] = [:], system: UInt64, systemCharacters: Int = 0,
    settings: UInt64 = 0, messages: [UInt64], blocks: [Int]
  ) {
    self.tools = tools
    self.toolHashes = toolHashes
    self.system = system
    self.systemCharacters = systemCharacters
    self.settings = settings
    self.messages = messages
    self.blocks = blocks
  }

  /// The fingerprint of `request`.
  public init(_ request: AI.Request) throws {
    let encoder = KtenEncoder()
    tools = Self.hash(try encoder.encode(request.tools))
    toolHashes = Dictionary(
      try request.tools.map { ($0.name, Self.hash(try encoder.encode($0))) }, uniquingKeysWith: { first, _ in first })
    let instructions = request.instructions ?? ""
    system = Self.hash(Data(instructions.utf8))
    systemCharacters = instructions.count
    settings = Self.hash(try encoder.encode(Settings(
      effort: request.reasoningEffort.map { "\($0)" }, lifetime: request.caching.map { "\($0.lifetime)" },
      breakpoints: request.caching.map { $0.breakpoints.map { "\($0)" }.sorted() } ?? [])))
    messages = try request.messages.map { Self.hash(try encoder.encode($0)) }
    blocks = request.messages.map(Self.blockCount)
  }

  /// Every message's content blocks together.
  public var blockCount: Int { blocks.reduce(0, +) }

  /// The first message that differs from `earlier`'s, or nil when this
  /// request's messages extend `earlier`'s.
  public func firstChangedMessage(since earlier: PromptFingerprint) -> Int? {
    for (index, hash) in earlier.messages.enumerated() where index >= messages.count || messages[index] != hash {
      return index
    }
    return nil
  }

  /// `value` as sixteen hex digits, for storing.
  public static func hex(_ value: UInt64) -> String {
    let digits = String(value, radix: 16)
    return String(repeating: "0", count: 16 - digits.count) + digits
  }

  /// The 64-bit FNV-1a hash of `data`.
  public static func hash(_ data: Data) -> UInt64 {
    data.reduce(14_695_981_039_346_656_037 as UInt64) { hash, byte in
      (hash ^ UInt64(byte)) &* 1_099_511_628_211
    }
  }

  private struct Settings: Encodable {
    var effort: String?
    var lifetime: String?
    var breakpoints: [String]
  }

  private static func blockCount(_ message: AI.Message) -> Int {
    switch message {
    case .user(let parts): parts.count
    case .assistant(let parts): parts.count
    case .toolResults(let results): results.count
    }
  }
}
