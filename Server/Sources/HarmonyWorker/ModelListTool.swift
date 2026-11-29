import Foundation
import HarmonyCore
import Kten
import KwiftDB

/// The chat tool `list_models`: the models the person can use, found by what
/// they called one, in a short list (docs/DATA.md, Listing models).
struct ModelListTool: Sendable {
  /// The tool's name, as the prompt library's `tool.list_models` names it.
  static let name = "list_models"

  /// The exact input schema offered to the model.
  struct Input: KtenSchemaProviding {
    /// What the person called the model, such as `luna 6`; empty for the
    /// first few.
    var matching: String

    static var ktenSchema: KtenSchema {
      .object(fields: [KtenField("matching", schema: .string)])
    }
  }

  let owner: String
  let database: Database

  /// Whether a reply in `conversation` is offered the tool: a chat; Work
  /// lists models with `HSR.models(matching:)`.
  static func offered(to conversation: ConversationRecord?) -> Bool {
    conversation?.kind == .chat
  }

  var tool: AgentTool<Input, String> {
    AgentTool(name: Self.name) { input in try await list(input) }
  }

  /// One line per model: `provider/model`, its name, and its efforts.
  private func list(_ input: Input) async throws -> String {
    let owner = owner
    let providers = try await WorkerReads.read(database) { rows in
      try await AccountModels.providers(of: owner, in: rows)
    }
    let query = input.matching.trimmingCharacters(in: .whitespacesAndNewlines)
    let found = ModelSearch.find(query.isEmpty ? nil : query, in: ModelChoice.all(in: providers))
    guard !found.isEmpty else { return "No model matches `\(query)`." }
    return found.map { model in
      model.efforts.isEmpty
        ? "\(model.id) — \(model.name)"
        : "\(model.id) — \(model.name) (efforts: \(model.efforts.joined(separator: ", ")))"
    }.joined(separator: "\n")
  }
}
