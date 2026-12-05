import AI
import Foundation
import Kten

/// Converts Kten declarations and values to the JSON-shaped types required by the AI SDK.
///
/// This is the only HarmonyCore file that handles `AI.JSONValue`. Provider
/// requests, tool-call arguments, and tool results cross this boundary here;
/// application tools and persisted records remain Kten/Codable values.
struct AgentAIBoundary: Sendable {
  /// Converts typed tool declarations into the AI SDK's model-call descriptions.
  ///
  /// With `purpose`, `description` is required and described by `purpose`:
  /// what the call does, for the person.
  func toolDefinitions(_ definitions: [AgentToolDefinition], purpose: String? = nil) throws -> [AI.Tool] {
    try definitions.map { definition in
      let tool = definition.tool
      var schema = try jsonSchema(for: Self.described(tool, required: purpose != nil))
      if let purpose, Self.addsDescription(tool), case .object(var object) = schema,
         case .object(var properties)? = object["properties"] {
        properties[Self.descriptionField] = .object(["type": .string("string"), "description": .string(purpose)])
        object["properties"] = .object(properties)
        schema = .object(object)
      }
      return AI.Tool(name: tool.name, description: definition.description, inputSchema: AI.Schema(schema))
    }
  }

  /// The tool's schema with a `description` string as its last field: every
  /// tool takes what the model says the call does as an ordinary argument,
  /// which the tool may ignore. A tool whose own argument says it already
  /// (``AnyAgentTool/purposeField``), or that has its own `description`,
  /// keeps its schema.
  static func described(_ tool: any AnyAgentTool, required: Bool = false) -> KtenSchema {
    let schema = tool.inputSchema
    guard addsDescription(tool), case .object(let fields, let additional) = schema else { return schema }
    return .object(
      fields: fields + [KtenField(descriptionField, schema: .string, required: required)],
      allowsAdditionalFields: additional)
  }

  /// What the model said a call does: the tool's purpose argument, else its
  /// `description`.
  func purpose(of arguments: KtenValue, tool: any AnyAgentTool) -> String? {
    guard case .object(let object) = arguments,
          case .string(let text)? = object[Self.purposeName(of: tool)] else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// The arguments the person reads: the tool's own, in its schema's order,
  /// without the added `description` and the hidden ones. A tool's own
  /// purpose argument, such as `objective`, stays.
  func fields(of arguments: KtenValue, tool: any AnyAgentTool) -> [ToolCallField] {
    guard case .object(let fields, _) = tool.inputSchema, case .object(var object) = arguments else {
      return ToolCallText.fields(arguments)
    }
    if addsDescription(tool) { object[Self.descriptionField] = nil }
    for hidden in tool.hiddenFields { object[hidden] = nil }
    return ToolCallText.fields(.object(object), order: fields.map(\.name))
  }

  private static let descriptionField = "description"

  private static func purposeName(of tool: any AnyAgentTool) -> String {
    tool.purposeField ?? descriptionField
  }

  /// Whether the tool is given the `description` argument.
  private func addsDescription(_ tool: any AnyAgentTool) -> Bool { Self.addsDescription(tool) }

  private static func addsDescription(_ tool: any AnyAgentTool) -> Bool {
    guard tool.purposeField == nil, case .object(let fields, _) = tool.inputSchema else { return false }
    return !fields.contains { $0.name == descriptionField }
  }

  /// A model can supply the call's display description alongside an explicit
  /// purpose such as a search objective. Consume only that top-level metadata.
  /// A tool's own description field, nested values and unknown keys still
  /// follow the declared schema.
  func typedArguments(_ value: AI.JSONValue, tool: any AnyAgentTool) throws -> KtenValue {
    let schema = Self.described(tool)
    guard tool.purposeField != nil, case .object(let fields, _) = schema,
          !fields.contains(where: { $0.name == Self.descriptionField }),
          case .object(var input) = value, let metadata = input.removeValue(forKey: Self.descriptionField) else {
      return try ktenValue(from: value, schema: schema)
    }
    switch metadata {
    case .string, .null: return try ktenValue(from: .object(input), schema: schema)
    default: throw AgentAIBoundaryError.typeMismatch
    }
  }

  /// Converts one Kten tool result into an SDK tool-result value.
  func sdkValue(_ value: KtenValue) throws -> AI.JSONValue {
    switch value {
    case .null: return .null
    case .bool(let value): return .bool(value)
    case .signed(let value): return .integer(value)
    case .unsigned(let value):
      guard value <= UInt64(Int64.max) else { throw AgentAIBoundaryError.integerOutOfRange }
      return .integer(Int64(value))
    case .floating(let value): return .number(value)
    case .string(let value): return .string(value)
    case .bytes(let value): return .string(Data(value).base64EncodedString())
    case .array(let values): return .array(try values.map(sdkValue))
    case .object(let fields):
      return .object(try fields.mapValues(sdkValue))
    }
  }

  /// `text` from a source Harmony does not trust, such as a folder's files,
  /// as it goes between `<tag>` and `</tag>`: nothing in it reads as either,
  /// so it cannot end its section early or open another.
  func enclosed(_ text: String, in tag: String) -> String {
    text.replacingOccurrences(
      of: "<(?=[\\s/\\u200B-\\u200D\\uFEFF]*\(NSRegularExpression.escapedPattern(for: tag)))", with: "&lt;",
      options: [.regularExpression, .caseInsensitive])
  }

  /// Renders an SDK value as readable context while keeping SDK value handling here.
  func display(_ value: AI.JSONValue) -> String {
    switch value {
    case .null: return "null"
    case .bool(let value): return value ? "true" : "false"
    case .integer(let value): return String(value)
    case .number(let value): return String(value)
    case .string(let value): return value
    case .array(let values): return "[" + values.map(display).joined(separator: ", ") + "]"
    case .object(let fields):
      let entries = fields.keys.sorted().compactMap { key in
        fields[key].map { "\(key): \(display($0))" }
      }
      return "{" + entries.joined(separator: ", ") + "}"
    }
  }

  private func ktenValue(from value: AI.JSONValue, schema: KtenSchema) throws -> KtenValue {
    switch schema {
    case .optional(let wrapped):
      if case .null = value { return .null }
      return try ktenValue(from: value, schema: wrapped)
    case .bytes:
      guard case .string(let encoded) = value,
        let bytes = Data(base64Encoded: encoded)
      else { throw AgentAIBoundaryError.invalidBase64 }
      return .bytes(Array(bytes))
    case .array(let elementSchema):
      guard case .array(let values) = value else { throw AgentAIBoundaryError.typeMismatch }
      return .array(try values.map { try ktenValue(from: $0, schema: elementSchema) })
    case .object(let fields, let allowsAdditionalFields):
      guard case .object(let object) = value else { throw AgentAIBoundaryError.typeMismatch }
      let schemas = Dictionary(uniqueKeysWithValues: fields.map { ($0.name, $0.schema) })
      var converted: [String: KtenValue] = [:]
      for (name, fieldValue) in object {
        if let fieldSchema = schemas[name] {
          converted[name] = try ktenValue(from: fieldValue, schema: fieldSchema)
        } else if allowsAdditionalFields {
          converted[name] = try genericKtenValue(from: fieldValue)
        } else {
          throw AgentAIBoundaryError.unknownSchemaField(name)
        }
      }
      return .object(converted)
    default:
      return try genericKtenValue(from: value)
    }
  }

  private func genericKtenValue(from value: AI.JSONValue) throws -> KtenValue {
    switch value {
    case .null: .null
    case .bool(let value): .bool(value)
    case .integer(let value): .signed(value)
    case .number(let value): .floating(value)
    case .string(let value): .string(value)
    case .array(let values): .array(try values.map(genericKtenValue))
    case .object(let fields): .object(try fields.mapValues(genericKtenValue))
    }
  }

  private func jsonSchema(for schema: KtenSchema) throws -> AI.JSONValue {
    switch schema {
    case .null:
      return .object(["type": .string("null")])
    case .boolean:
      return .object(["type": .string("boolean")])
    case .integer:
      return .object(["type": .string("integer")])
    case .number:
      return .object(["type": .string("number")])
    case .string:
      return .object(["type": .string("string")])
    case .bytes:
      return .object([
        "type": .string("string"),
        "contentEncoding": .string("base64"),
        "contentMediaType": .string("application/octet-stream"),
      ])
    case .array(let element):
      return .object(["type": .string("array"), "items": try jsonSchema(for: element)])
    case .enumeration(let choices):
      return .object([
        "type": .string("string"),
        "enum": .array(choices.map(AI.JSONValue.string)),
      ])
    case .optional(let wrapped):
      return .object([
        "anyOf": .array([
          try jsonSchema(for: wrapped),
          .object(["type": .string("null")]),
        ])
      ])
    case .object(let fields, let allowsAdditionalFields):
      var properties: [String: AI.JSONValue] = [:]
      var required: [AI.JSONValue] = []
      for field in fields {
        guard properties[field.name] == nil else {
          throw AgentAIBoundaryError.duplicateSchemaField(field.name)
        }
        properties[field.name] = try jsonSchema(for: field.schema)
        if field.isRequired { required.append(.string(field.name)) }
      }
      var object: [String: AI.JSONValue] = [
        "type": .string("object"),
        "properties": .object(properties),
        "additionalProperties": .bool(allowsAdditionalFields),
      ]
      if !required.isEmpty { object["required"] = .array(required) }
      return .object(object)
    }
  }
}

/// A typed mismatch or unsupported conversion at the AI SDK boundary.
enum AgentAIBoundaryError: Error, Sendable, LocalizedError {
  case typeMismatch
  case integerOutOfRange
  case invalidBase64
  case duplicateSchemaField(String)
  case unknownSchemaField(String)

  var errorDescription: String? {
    switch self {
    case .typeMismatch: "A model tool argument did not match its typed Kten schema."
    case .integerOutOfRange: "A tool result integer exceeds the AI SDK's signed integer range."
    case .invalidBase64: "A byte-valued tool argument was not valid base64 text."
    case .duplicateSchemaField(let name): "A Kten tool schema repeats the field \(name)."
    case .unknownSchemaField(let name): "A tool argument contains undeclared field \(name)."
    }
  }
}
