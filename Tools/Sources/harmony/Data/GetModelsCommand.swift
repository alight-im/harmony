import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get models`: the provider catalog the server publishes.
struct GetModelsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "models", abstract: "List the providers and their models.")

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let providers = try await connection.resolve().connect { try await $0.models().synced() }
    try output.print(providers) {
      providers.flatMap { provider in
        ["\(provider.provider)  \(provider.available ? "available" : "unavailable")  \(provider.name)"]
          + provider.models.map { model in
            let efforts = model.reasoningEfforts.isEmpty ? "" : "  efforts: \(model.reasoningEfforts.joined(separator: ", "))"
            return "  \(provider.provider)/\(model.model)  \(model.displayName)\(efforts)"
          }
      }.joined(separator: "\n")
    }
  }
}
