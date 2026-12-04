/// One page of message queues on an ACS control plane.
public struct HSRACSQueuePage: Codable, Sendable, Equatable {
  /// The queues visible to the caller.
  public let items: [Queue]
  /// The offset for the next page, absent after the last page.
  public let nextOffset: Int?

  /// The settings of one message queue.
  public struct Queue: Codable, Sendable, Equatable {
    /// Queue identifier, display name, owning project and region.
    public let id: String
    public let name: String
    public let project: String
    public let region: String
    /// Seconds before an unacknowledged message becomes visible again.
    public let visibilityTimeout: Int
    /// Queue receiving undeliverable messages, if configured.
    public let deadLetter: String?
    /// Number of delivery attempts before dead-lettering.
    public let maxReceive: Int
    /// Worker that consumes deliveries, if configured.
    public let subscriber: String?
    /// Whether delivery is ordered within each message group.
    public let fifo: Bool?
    /// Lifetime of messages in seconds, absent when there is no expiry.
    public let retentionSeconds: Int?
    /// Creation time in ISO 8601 format.
    public let createdAt: String
  }
}
