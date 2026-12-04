import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyManagement

/// `harmony logins add`: links a model login for one computer, which holds
/// it and is the only one that uses it (docs/DATA.md, Model logins).
struct LoginsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "logins",
    abstract: "Link model logins for one of your computers.",
    subcommands: [Add.self]
  )

  struct Add: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "add",
      abstract: "Sign in to a provider for a computer (Cloud by default).",
      discussion: """
        Claude and OpenAI sign in in the browser: open the address printed, sign in, then paste \
        the address the browser ends on (it may show that the page cannot be reached). NVIDIA NIM, \
        OpenRouter and Devin take an API key with --key (- reads it from standard input).
        """
    )

    @Argument(help: "claude, openai, nvidiaNIM, openRouter or devin.")
    var provider: String

    @Option(help: "`cloud`, or a machine's id, machine id or name.")
    var computer: String = "cloud"

    @Option(help: "The API key, or - to read it from standard input.")
    var key: String?

    @Option(help: "A label for an API key.")
    var label: String = ""

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      guard let provider = ModelLoginProvider(rawValue: provider) else {
        throw ValidationError("unknown provider \(provider)")
      }
      let named = computer
      let apiKey = try key.map { $0 == "-" ? (readLine(strippingNewline: true) ?? "") : $0 }
      let label = label
      try await connection.resolve().connect(timeout: nil) { connection in
        let holder = try await Self.holder(named, on: connection)
        if provider.usesAPIKey {
          guard let apiKey, !apiKey.isEmpty else { throw ValidationError("\(provider.title) needs --key") }
          try await connection.addModelLoginKey(ModelLoginKey(
            provider: provider, apiKey: apiKey, label: label, at: millisecondsNow(), device: holder))
          Console.standard("linked a \(provider.title) key")
          return
        }
        try await Self.signIn(provider, holder: holder, on: connection)
      }
    }

    /// The device that will hold the login: Cloud's, or the named machine's.
    static func holder(_ named: String, on connection: HarmonyConnection) async throws -> String {
      if named.caseInsensitiveCompare("cloud") == .orderedSame {
        guard let device = try await connection.cloud().synced().device else {
          throw ValidationError("your Cloud has not started yet; run `harmony cloud start` and try again once it is online")
        }
        return device
      }
      return try await TunnelDeviceReference(text: named).resolve(on: connection).device
    }

    /// The browser sign-in: the server writes the authorize address, the
    /// person signs in and pastes where the browser came back to.
    static func signIn(_ provider: ModelLoginProvider, holder: String, on connection: HarmonyConnection) async throws {
      let request = UUID().uuidString.lowercased()
      // The address the provider sends the browser back to; nothing listens
      // there, the person pastes it instead.
      let port: Int64 = provider == .claude ? 54545 : 1455
      try await connection.startModelLogin(ModelLoginStart(
        request: request, provider: provider, port: port, at: millisecondsNow(), device: holder))
      let opened = try await state(of: request, on: connection) { $0.state != .starting }
      guard opened.state == .open, let link = opened.url else {
        throw ValidationError(opened.error ?? "the server could not start the sign-in")
      }
      Console.standard("Open this address, sign in, then paste the address your browser ends on:\n\(link)")
      guard let pasted = readLine(strippingNewline: true), let items = URLComponents(string: pasted)?.queryItems else {
        try await connection.finishModelLogin(ModelLoginFinish(request: request, error: "No address was pasted."))
        throw ValidationError("no address was pasted")
      }
      func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
      try await connection.finishModelLogin(ModelLoginFinish(
        request: request, code: value("code"), state: value("state"), client: value("client_id"),
        error: value("error")))
      let settled = try await state(of: request, on: connection) { $0.state.isFinal }
      guard settled.state == .linked else { throw ValidationError(settled.error ?? "the sign-in failed") }
      Console.standard("linked the \(provider.title) login")
    }

    private static func state(
      of request: String, on connection: HarmonyConnection, until done: (ModelLoginRequest) -> Bool
    ) async throws -> ModelLoginRequest {
      for try await update in connection.modelLoginRequest(request).values {
        if let update, done(update) { return update }
      }
      throw CancellationError()
    }
  }
}
