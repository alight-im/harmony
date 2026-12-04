/// Arguments of `harmony-bot-computer`: where the Chat Bot runs.
public struct BotComputerSave: Codable, Sendable, Equatable {
  /// A tunnel device id of the caller's, or nil for no computer.
  public var computer: String?
  public var at: Int64

  public init(computer: String?, at: Int64) {
    self.computer = computer
    self.at = at
  }
}
