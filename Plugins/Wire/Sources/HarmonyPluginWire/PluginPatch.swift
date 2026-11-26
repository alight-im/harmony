/// The changes that turn one tree into the next, keyed by node identity.
///
/// A path starts with the root's key and names each node down to the target.
public struct PluginPatch: Codable, Hashable, Sendable {
  public enum Operation: Codable, Hashable, Sendable {
    /// Replaces what the node at `path` is, keeping its children.
    case update(path: [PluginKey], node: PluginNode)
    case remove(path: [PluginKey])
    /// Inserts `node` (with its subtree) among the children of `parent`; an
    /// empty `parent` replaces the whole tree.
    case insert(parent: [PluginKey], index: Int, node: PluginNode)
    /// Orders the children of `parent` by `keys`.
    case reorder(parent: [PluginKey], keys: [PluginKey])
  }

  public var operations: [Operation]
  /// The animation the state change ran under; the host animates the patch with it.
  public var animation: PluginAnimation?

  public init(operations: [Operation], animation: PluginAnimation? = nil) {
    self.operations = operations
    self.animation = animation
  }

  public var isEmpty: Bool { operations.isEmpty }
}

public enum PluginAnimation: Codable, Hashable, Sendable {
  case `default`
  case linear(duration: Double)
  case easeIn(duration: Double)
  case easeOut(duration: Double)
  case easeInOut(duration: Double)
  case spring(response: Double, dampingFraction: Double)
}

extension PluginNode {
  /// Applies `patch` to the tree this node is the root of. An operation whose
  /// path names no node is skipped.
  public mutating func apply(_ patch: PluginPatch) {
    for operation in patch.operations {
      switch operation {
      case .update(let path, let node):
        modify(path.dropFirst()) { target in
          let children = target.children
          target = node
          target.children = children
        }
      case .remove(let path):
        guard let last = path.last else { continue }
        modify(path.dropFirst().dropLast()) { $0.children.removeAll { $0.key == last } }
      case .insert(let parent, let index, let node):
        if parent.isEmpty {
          self = node
          continue
        }
        modify(parent.dropFirst()) { target in
          target.children.insert(node, at: min(max(0, index), target.children.count))
        }
      case .reorder(let parent, let keys):
        modify(parent.dropFirst()) { target in
          let byKey = Dictionary(target.children.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
          target.children = keys.compactMap { byKey[$0] }
        }
      }
    }
  }

  private mutating func modify(_ path: ArraySlice<PluginKey>, _ change: (inout PluginNode) -> Void) {
    guard let first = path.first else {
      change(&self)
      return
    }
    guard let index = children.firstIndex(where: { $0.key == first }) else { return }
    children[index].modify(path.dropFirst(), change)
  }
}
