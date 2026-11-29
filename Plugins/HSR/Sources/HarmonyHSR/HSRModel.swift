// HSR script SDK: part of the HarmonyHSR module every Work script imports.
/// A model a sub-agent may use (docs/DATA.md, Sub-agents).
public struct HSRModel: Codable, Sendable, Equatable {
  /// `provider/model`, as `HSR.agents.spawn` takes it.
  public var id: String
  public var name: String
  /// The efforts it takes, for `effort`; empty when it takes none.
  public var efforts: [String]

  public init(id: String, name: String, efforts: [String]) {
    self.id = id
    self.name = name
    self.efforts = efforts
  }
}
