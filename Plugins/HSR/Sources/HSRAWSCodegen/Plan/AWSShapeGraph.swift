/// Facts about a service's shapes the planner needs before it names
/// anything: which shapes outputs reach (their members are all optional,
/// since AWS leaves "required" output members out at times), which members
/// close a cycle of structures (they are stored indirectly), and which
/// structures are tags or filters.
struct AWSShapeGraph: Sendable {
  let shapes: [String: BotocoreService.Shape]
  let outputReachable: Set<String>
  /// `Shape.member` edges that close a cycle of structures.
  let indirectMembers: Set<String>

  init(_ service: BotocoreService, outputs: [String]) {
    shapes = service.shapes
    var reached: Set<String> = []
    var pending = outputs
    while let name = pending.popLast() {
      guard reached.insert(name).inserted, let shape = service.shapes[name] else { continue }
      pending += Self.children(shape)
    }
    outputReachable = reached
    indirectMembers = Self.cycles(service.shapes)
  }

  /// The shapes a shape refers to.
  static func children(_ shape: BotocoreService.Shape) -> [String] {
    (shape.members?.values.map(\.shape) ?? []) + [shape.member?.shape, shape.key?.shape, shape.value?.shape].compactMap { $0 }
  }

  /// Members holding a structure directly (not in a list or map) that lie on
  /// a cycle of such members: Tarjan's strongly connected components.
  private static func cycles(_ shapes: [String: BotocoreService.Shape]) -> Set<String> {
    var edges: [String: [(member: String, target: String)]] = [:]
    for (name, shape) in shapes where shape.type == "structure" && shape.union != true {
      for (member, reference) in shape.members ?? [:] {
        if let target = shapes[reference.shape], target.type == "structure", target.union != true, target.document != true {
          edges[name, default: []].append((member, reference.shape))
        }
      }
    }
    var index = 0
    var indices: [String: Int] = [:]
    var lowlinks: [String: Int] = [:]
    var stack: [String] = []
    var onStack: Set<String> = []
    var component: [String: Int] = [:]
    var componentCount = 0
    func connect(_ node: String) {
      indices[node] = index
      lowlinks[node] = index
      index += 1
      stack.append(node)
      onStack.insert(node)
      for edge in edges[node] ?? [] {
        if indices[edge.target] == nil {
          connect(edge.target)
          lowlinks[node] = min(lowlinks[node] ?? 0, lowlinks[edge.target] ?? 0)
        } else if onStack.contains(edge.target) {
          lowlinks[node] = min(lowlinks[node] ?? 0, indices[edge.target] ?? 0)
        }
      }
      if lowlinks[node] == indices[node] {
        while let top = stack.popLast() {
          onStack.remove(top)
          component[top] = componentCount
          if top == node { break }
        }
        componentCount += 1
      }
    }
    for node in edges.keys.sorted() where indices[node] == nil { connect(node) }
    var result: Set<String> = []
    for (name, list) in edges {
      for edge in list where component[name] == component[edge.target] {
        result.insert("\(name).\(edge.member)")
      }
    }
    return result
  }

  /// How a structure spells tags, when it is exactly a key and a value.
  func tagSpelling(_ name: String) -> AWSKeyValueSpelling? {
    guard let shape = shapes[name], shape.type == "structure", let members = shape.members, members.count == 2 else {
      return nil
    }
    let strings = members.values.allSatisfy { shapes[$0.shape]?.type == "string" }
    guard strings else { return nil }
    if members["Key"] != nil, members["Value"] != nil { return .pascal }
    if members["key"] != nil, members["value"] != nil { return .camel }
    return nil
  }

  /// Whether a structure is an EC2-style filter: `Name` and `Values`.
  func isFilter(_ name: String) -> Bool {
    guard let shape = shapes[name], shape.type == "structure", let members = shape.members, members.count == 2,
      let nameMember = members["Name"], let values = members["Values"],
      shapes[nameMember.shape]?.type == "string", let list = shapes[values.shape], list.type == "list",
      let element = list.member, shapes[element.shape]?.type == "string"
    else { return false }
    return true
  }
}
