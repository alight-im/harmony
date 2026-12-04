import AuthenticationServices
import Foundation
import HarmonyClient
import HarmonyCore
import Logging
import SwiftUI
import _AuthenticationServices_SwiftUI

/// Links one model login (docs/DATA.md, Model logins): opens the loopback
/// listener, asks the server for the authorize URL, shows it in a web
/// authentication session, and hands the callback back to the server, which
/// trades the code for tokens.
@MainActor
struct ModelLoginSignIn {
  let connection: HarmonyConnection
  let minter: Minter
  let session: WebAuthenticationSession

  private static let logger = Logger(label: "harmony.model-login")

  /// Signs in with `provider`. Returns once the login is linked; throws
  /// ``ModelLoginSignInFailure`` with the reason when it is not, and
  /// `CancellationError` when the person closed the sign-in.
  /// The login is held by `device`, the computer it is for, and used only
  /// there (docs/DATA.md, Model logins).
  func run(_ provider: ModelLoginProvider, for device: String?) async throws {
    guard !provider.usesAPIKey else {
      throw ModelLoginSignInFailure("\(provider.title) uses an API key instead of browser sign-in.")
    }
    let listener = try await LoopbackCallbackListener.open(port: provider.callbackPort)
    defer { listener.close() }
    let request = minter.id()
    try await connection.startModelLogin(
      ModelLoginStart(
        request: request, provider: provider, port: Int64(listener.port), at: minter.now(), device: device))

    let opened = try await state(of: request) { $0.state != .starting }
    guard opened.state == .open, let link = opened.url.flatMap(URL.init(string:)) else {
      throw ModelLoginSignInFailure(opened.error ?? "The server could not start the sign-in.")
    }

    let callback: URL
    do {
      callback = try await returned(from: link, to: listener, path: provider.callbackPath)
    } catch {
      do {
        try await connection.finishModelLogin(
          ModelLoginFinish(request: request, error: "The sign-in was closed."))
      } catch {
        Self.logger.error("could not tell the server the sign-in was closed", metadata: ["error": "\(error)"])
      }
      if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
        throw CancellationError()
      }
      throw error
    }

    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    let refusal = value("error").map {
      [$0, value("error_description")].compactMap(\.self).joined(separator: ": ")
    }
    try await connection.finishModelLogin(
      ModelLoginFinish(
        request: request, code: value("code"), state: value("state"), client: value("client_id"),
        error: refusal))

    let settled = try await state(of: request) { $0.state.isFinal }
    if settled.state == .failed {
      throw ModelLoginSignInFailure(settled.error ?? "The sign-in failed.")
    }
  }

  /// The URL the browser came back with: the listener's catch, which closes
  /// the web session. The session itself never matches its callback, since
  /// the redirect is plain `http` to the loopback address; it only ends this
  /// early when the person closes it.
  private func returned(from link: URL, to listener: LoopbackCallbackListener, path: String)
    async throws -> URL
  {
    let session = session
    let browse: @MainActor @Sendable () async throws -> Void = {
      _ = try await session.authenticate(
        using: link, callbackURLScheme: "harmony-model-login", preferredBrowserSession: .ephemeral)
    }
    return try await withThrowingTaskGroup(of: URL?.self) { group in
      group.addTask { try await listener.callback(path: path) }
      group.addTask {
        try await browse()
        return nil
      }
      defer { group.cancelAll() }
      while let result = try await group.next() {
        if let url = result { return url }
      }
      throw CancellationError()
    }
  }

  /// The request's first state that `done` accepts.
  private func state(of request: String, until done: (ModelLoginRequest) -> Bool) async throws
    -> ModelLoginRequest
  {
    for try await update in connection.modelLoginRequest(request).values {
      if let update, done(update) { return update }
    }
    throw CancellationError()
  }
}
