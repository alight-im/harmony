extension PluginNode {
  /// The patch that turns this tree into `next`, keyed by node identity:
  /// updates where a node changed, removes and inserts where children came
  /// and went, and a reorder where the kept children moved.
  public func patch(to next: PluginNode, animation: PluginAnimation? = nil) -> PluginPatch {
    guard key == next.key else {
      return PluginPatch(operations: [.insert(parent: [], index: 0, node: next)], animation: animation)
    }
    var operations: [PluginPatch.Operation] = []
    Self.diff(self, next, path: [key], into: &operations)
    return PluginPatch(operations: operations, animation: animation)
  }

  /// The node without its children: what an `update` carries.
  var shallow: PluginNode {
    var node = self
    node.children = []
    return node
  }

  private static func diff(_ old: PluginNode, _ new: PluginNode, path: [PluginKey], into operations: inout [PluginPatch.Operation]) {
    if old.shallow != new.shallow { operations.append(.update(path: path, node: new.shallow)) }
    let oldKeys = Set(old.children.map(\.key))
    let newKeys = Set(new.children.map(\.key))
    for child in old.children where !newKeys.contains(child.key) {
      operations.append(.remove(path: path + [child.key]))
    }
    for (index, child) in new.children.enumerated() where !oldKeys.contains(child.key) {
      operations.append(.insert(parent: path, index: index, node: child))
    }
    let keptOld = old.children.map(\.key).filter(newKeys.contains)
    let keptNew = new.children.map(\.key).filter(oldKeys.contains)
    if keptOld != keptNew {
      operations.append(.reorder(parent: path, keys: new.children.map(\.key)))
    }
    let oldByKey = Dictionary(old.children.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    for child in new.children {
      if let before = oldByKey[child.key] { diff(before, child, path: path + [child.key], into: &operations) }
    }
  }
}
