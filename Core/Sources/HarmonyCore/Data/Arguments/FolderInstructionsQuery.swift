/// `harmony-folder-instructions`: what one conversation's folder told the agent.
public struct FolderInstructionsQuery: Codable, Sendable, Equatable {
  public var conversation: String
  public init(conversation: String) { self.conversation = conversation }
}
