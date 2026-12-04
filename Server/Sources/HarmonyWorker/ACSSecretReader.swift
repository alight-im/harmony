import AI
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Reads secret values from ACS Secrets with the server's ACS credential:
/// the same control plane and bearer token as the ACS Storage Vault
/// (`ACS_VAULT_URL`, `ACS_VAULT_TOKEN`; ``ACSVaultConfiguration``), over the
/// server's own ``HTTPTransport``.
///
/// It reads `GET v1/secrets/<name>/value`, ACS's one plaintext path, which
/// resolves a secret by id or name; the token needs `secrets:GetValue` on the
/// secrets it reads. A value is returned to the caller and never logged or
/// put in an error.
public struct ACSSecretReader: Sendable {
  /// The ACS control plane, such as `https://us-west-2.alight.im`.
  public let baseURL: URL
  private let token: String
  private let transport: any HTTPTransport

  /// A reader for the control plane at `baseURL`, authenticating with
  /// `token`.
  public init(baseURL: URL, token: String, transport: any HTTPTransport) {
    self.baseURL = baseURL
    self.token = token
    self.transport = transport
  }

  /// The newest value of the secret `name`, or why there is none. Throws
  /// ``ServerSecretsError/refused(name:status:message:)`` when ACS answers
  /// anything else, and the transport's error when ACS cannot be reached.
  public func value(of name: String) async throws -> ACSSecretValue {
    guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
      throw ServerSecretsError.refused(name: name, status: 0, message: "not a secret name")
    }
    let url = baseURL
      .appending(path: "v1")
      .appending(path: "secrets")
      .appending(path: name)
      .appending(path: "value")
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    var body = Data()
    for try await chunk in response.body {
      body.append(chunk)
    }
    switch response.head.status {
    case 200 ..< 300:
      guard let text = String(data: body, encoding: .utf8) else { throw ServerSecretsError.notText(name: name) }
      return .text(text)
    case 404:
      return .notSet
    case 409:
      return .disabled
    default:
      // An error answer is ACS's own message, never a value; it is cut short
      // so a misrouted response cannot flood the log.
      let message = String(decoding: body.prefix(300), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw ServerSecretsError.refused(name: name, status: response.head.status, message: message)
    }
  }
}
