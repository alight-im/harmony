/// Gathers the lists a running tool shows the person, beside the answer it
/// gives the model (PLUGIN_ARCHITECTURE.md, Showing results).
///
/// The harness gives each tool call one, as the task-local ``current``, and
/// reports what it holds once the call answered.
public actor AgentToolShownLists {
  /// The lists of the call the current task runs; nil outside a reply's tools.
  @TaskLocal public static var current: AgentToolShownLists?

  public private(set) var lists: [ShownList] = []

  public init() {}

  public func add(_ lists: [ShownList]) { self.lists += lists }
}
