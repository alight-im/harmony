import Foundation

/// Recently opened conversations whose rows should stay live on this device.
public actor ConversationTracking {
  private struct Persisted: Codable {
    let version: Int
    let ids: [String]
  }

  private static let persistenceVersion = 1
  private static let maximumTrackedConversations = 32

  private var ids: [String]
  private let file: URL?
  private var listeners: [UUID: AsyncStream<[String]>.Continuation] = [:]

  public init(directory: URL? = nil) throws {
    file = directory?.appending(path: "tracked-conversations.plist")
    if let file, FileManager.default.fileExists(atPath: file.path) {
      let data = try Data(contentsOf: file)
      let decoder = PropertyListDecoder()
      do {
        let stored = try decoder.decode(Persisted.self, from: data)
        ids = Array(stored.ids.suffix(Self.maximumTrackedConversations))
        if ids != stored.ids { try Self.persist(ids, to: file) }
      } catch DecodingError.typeMismatch {
        // The old format was an unordered, unbounded set of every row ever
        // displayed. Replaying it opened hundreds of live queries on launch;
        // it is only tracking metadata, so start fresh and let the current
        // recent page and opened conversation repopulate it. Anything that
        // is not that old format throws.
        let _: [String] = try decoder.decode([String].self, from: data)
        ids = []
        try Self.persist(ids, to: file)
      }
    } else {
      ids = []
    }
  }

  /// Promotes a conversation to most recent, evicting the oldest when full.
  public func track(_ id: String) throws {
    guard !id.isEmpty, id != ids.last else { return }
    var next = ids.filter { $0 != id }
    next.append(id)
    if next.count > Self.maximumTrackedConversations { next.removeFirst() }
    if let file { try Self.persist(next, to: file) }
    ids = next
    for (key, listener) in listeners {
      if case .terminated = listener.yield(ids) { listeners.removeValue(forKey: key) }
    }
  }

  /// The current window, oldest first. A slow reader can skip intermediate
  /// opens without losing an eviction because every update is complete.
  public func snapshots() -> AsyncStream<[String]> {
    let (stream, continuation) = AsyncStream.makeStream(of: [String].self, bufferingPolicy: .bufferingNewest(1))
    let key = UUID()
    continuation.onTermination = { [weak self] _ in
      Task { await self?.removeListener(key) }
    }
    listeners[key] = continuation
    continuation.yield(ids)
    return stream
  }

  private func removeListener(_ key: UUID) { listeners[key] = nil }

  private static func persist(_ ids: [String], to file: URL) throws {
    let stored = Persisted(version: persistenceVersion, ids: ids)
    try PropertyListEncoder().encode(stored).write(to: file, options: .atomic)
  }
}
