/// Arguments of `harmony-cloud-set`: what the caller wants of their Cloud
/// computer (docs/DATA.md, Where a conversation works).
public struct CloudComputerSet: Codable, Sendable, Equatable {
  public var desired: CloudComputerDesire
  public var at: Int64

  public init(desired: CloudComputerDesire, at: Int64) {
    self.desired = desired
    self.at = at
  }
}
