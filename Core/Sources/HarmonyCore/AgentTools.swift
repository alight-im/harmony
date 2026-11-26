import Kten

/// Receives a tool's live output while it runs, for display only.
public typealias AgentToolProgress = @Sendable (String) -> Void

/// A typed implementation of one model-callable operation.
public protocol AnyAgentTool: Sendable {
  /// The stable name shared by the Swift implementation and prompt library section.
  var name: String { get }

  /// The accepted typed argument schema.
  var inputSchema: KtenSchema { get }

  /// The argument that already says what a call does, such as a search's
  /// `objective`: the call's purpose, in place of the `description` every
  /// other tool is given. Nil gives the tool `description`.
  var purposeField: String? { get }

  /// Arguments the person is not shown, such as a search's `mode`.
  var hiddenFields: Set<String> { get }

  /// Decodes typed input, runs the implementation, and encodes its typed output.
  func call(arguments: KtenValue) async throws -> KtenValue

  /// Runs the implementation, reporting live output to `progress` when it has
  /// any. The default implementation reports none.
  func call(arguments: KtenValue, progress: AgentToolProgress) async throws -> KtenValue
}

extension AnyAgentTool {
  public var purposeField: String? { nil }
  public var hiddenFields: Set<String> { [] }

  public func call(arguments: KtenValue, progress: AgentToolProgress) async throws -> KtenValue {
    try await call(arguments: arguments)
  }
}

/// A generic Codable tool whose arguments and result remain typed in Swift.
///
/// The input model supplies a `KtenSchemaProviding` declaration. The model-
/// facing natural-language description is loaded separately from the
/// harness-owned Markdown prompt library.
public struct AgentTool<Input: KtenSchemaProviding, Output: Codable & Sendable>: AnyAgentTool {
  /// The registered identifier exposed to the model.
  public let name: String

  /// The schema used to validate and describe the typed input model.
  public var inputSchema: KtenSchema { Input.ktenSchema }

  public let purposeField: String?
  public let hiddenFields: Set<String>

  private let operation: @Sendable (Input, AgentToolProgress) async throws -> Output

  /// Creates a tool with typed Codable input and output models.
  public init(
    name: String,
    purposeField: String? = nil,
    hiddenFields: Set<String> = [],
    perform: @escaping @Sendable (Input) async throws -> Output
  ) {
    self.name = name
    self.purposeField = purposeField
    self.hiddenFields = hiddenFields
    operation = { input, _ in try await perform(input) }
  }

  /// Creates a tool whose operation can report live output while it runs.
  public init(
    name: String,
    purposeField: String? = nil,
    hiddenFields: Set<String> = [],
    performWithProgress perform: @escaping @Sendable (Input, AgentToolProgress) async throws -> Output
  ) {
    self.name = name
    self.purposeField = purposeField
    self.hiddenFields = hiddenFields
    operation = perform
  }

  /// Runs the operation after decoding its Kten value into the declared input type.
  public func call(arguments: KtenValue) async throws -> KtenValue {
    try await call(arguments: arguments, progress: { _ in })
  }

  /// Runs the operation with its live-output receiver after decoding its input.
  public func call(arguments: KtenValue, progress: AgentToolProgress) async throws -> KtenValue {
    let input = try KtenDecoder().decode(Input.self, from: arguments)
    let output = try await operation(input, progress)
    return try KtenEncoder().encodeValue(output)
  }
}

/// The complete typed declaration sent to the AI SDK adapter for one tool.
public struct AgentToolDefinition: Sendable {
  /// The implementation and its accepted Kten schema.
  public var tool: any AnyAgentTool

  /// The model-facing description loaded from the harness Markdown library.
  public var description: String

  /// Creates a tool definition from an implementation and Markdown description.
  public init(tool: any AnyAgentTool, description: String) {
    self.tool = tool
    self.description = description
  }
}

/// Validates and indexes tools for an agent harness.
public struct AgentToolRegistry: Sendable {
  private let toolsByName: [String: AgentToolDefinition]

  /// Creates a registry and resolves each tool description from Markdown.
  ///
  /// - Parameters:
  ///   - tools: Typed tool implementations.
  ///   - promptLibrary: The harness-owned Markdown document containing `tool.<name>` sections.
  /// - Throws: An error for duplicate names or missing Markdown descriptions.
  public init(tools: [any AnyAgentTool] = [], promptLibrary: AgentPromptLibrary) throws {
    var indexed: [String: AgentToolDefinition] = [:]
    for tool in tools {
      guard !tool.name.isEmpty else { throw AgentHarnessError.invalidToolName }
      guard indexed[tool.name] == nil else {
        throw AgentHarnessError.duplicateTool(tool.name)
      }
      indexed[tool.name] = AgentToolDefinition(
        tool: tool,
        description: try promptLibrary.toolDescription(named: tool.name)
      )
    }
    self.toolsByName = indexed
  }

  /// This registry with `tools` added, each described by its Markdown section.
  ///
  /// - Throws: An error for a name already registered or a missing description.
  public func adding(_ tools: [any AnyAgentTool], promptLibrary: AgentPromptLibrary) throws -> AgentToolRegistry {
    guard !tools.isEmpty else { return self }
    var indexed = toolsByName
    for definition in try AgentToolRegistry(tools: tools, promptLibrary: promptLibrary).definitions {
      guard indexed[definition.tool.name] == nil else { throw AgentHarnessError.duplicateTool(definition.tool.name) }
      indexed[definition.tool.name] = definition
    }
    return AgentToolRegistry(indexed: indexed)
  }

  private init(indexed: [String: AgentToolDefinition]) {
    toolsByName = indexed
  }

  /// This registry with only the tools named in `names`.
  public func restricted(to names: Set<String>) -> AgentToolRegistry {
    AgentToolRegistry(indexed: toolsByName.filter { names.contains($0.key) })
  }

  /// The registered names, sorted.
  public var names: [String] { toolsByName.keys.sorted() }

  /// Tool declarations in stable name order.
  public var definitions: [AgentToolDefinition] {
    toolsByName.keys.sorted().compactMap { toolsByName[$0] }
  }

  /// Returns whether the registry contains any callable tools.
  public var isEmpty: Bool { toolsByName.isEmpty }

  /// Finds a tool implementation by its model-facing name.
  public func tool(named name: String) -> AgentToolDefinition? { toolsByName[name] }
}
