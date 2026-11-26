import HarmonyPluginWire

extension PluginNode {
  /// The first node in this tree, itself included, depth first, that
  /// matches `predicate`.
  func first(where predicate: (PluginNode) -> Bool) -> PluginNode? {
    if predicate(self) { return self }
    for child in children {
      if let found = child.first(where: predicate) { return found }
    }
    return nil
  }
}
