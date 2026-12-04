/// Arguments of `harmony-tunnel-shown-press`: the button the person pressed in
/// a list a script showed, by its place. What it runs is stored with the
/// script's call and is not theirs to send.
public struct ShownActionPress: Codable, Sendable, Equatable {
  /// The new call's id, made by the caller.
  public var call: String
  public var source: ShownList.Source
  /// The row and the button, from 0.
  public var row: Int
  public var action: Int
  public var at: Int64

  public init(call: String, source: ShownList.Source, row: Int, action: Int, at: Int64) {
    self.call = call
    self.source = source
    self.row = row
    self.action = action
    self.at = at
  }
}

extension TunnelCallRecord {
  /// The button `press` names in the lists this call showed; nil when there
  /// is none at that place.
  func button(_ press: ShownActionPress) -> ShownList.Action? {
    guard let shown, shown.indices.contains(press.source.list) else { return nil }
    let rows = shown[press.source.list].rows
    guard rows.indices.contains(press.row) else { return nil }
    let actions = rows[press.row].actions
    return actions.indices.contains(press.action) ? actions[press.action] : nil
  }
}
