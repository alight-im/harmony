import AI
import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// One ACS sandbox as Harmony reads it from `v1/sandbox/sandboxes`
/// (Infrastructure: Sandbox, API).
public struct CloudSandbox: Codable, Sendable, Equatable {
  public enum State: String, Codable, Sendable {
    case running
    case paused
  }

  public var id: String
  /// Harmony's own id for whom the sandbox serves: the account (owner).
  public var subject: String
  public var state: State

  public init(id: String, subject: String, state: State) {
    self.id = id
    self.subject = subject
    self.state = state
  }
}

/// The ACS Sandbox calls the Cloud worker makes (Infrastructure: Sandbox).
public protocol CloudSandboxes: Sendable {
  /// The sandboxes made for `subject`.
  func sandboxes(of subject: String) async throws -> [CloudSandbox]
  /// Makes a sandbox from the Cloud template for `subject`, carrying the
  /// person's delegated Alight identity when `delegation` is set.
  func create(subject: String, delegation: String?) async throws -> CloudSandbox
  func pause(_ sandbox: String) async throws -> CloudSandbox
  func resume(_ sandbox: String) async throws -> CloudSandbox
  /// Deletes the sandbox; one already gone is not an error.
  func delete(_ sandbox: String) async throws
  /// A delegation token for the Alight account `alightSubject`, audience
  /// `acs`, scope `acs:sandbox.identity` (Infrastructure: Delegation between
  /// Alight services).
  func delegation(for alightSubject: String) async throws -> String
}

/// Where Harmony's Cloud sandboxes live (`HARMONY_CLOUD_ACS_URL`,
/// `HARMONY_CLOUD_ACS_PROJECT`, `HARMONY_CLOUD_ACS_TOKEN`).
public struct CloudSandboxConfiguration: Sendable, Equatable {
  public var baseURL: URL
  public var project: String
  /// Harmony's least-privilege ACS key: `sandbox:*` on its project and
  /// `organizations:Delegate` as the registered `harmony` service.
  public var token: String

  public init(baseURL: URL, project: String, token: String) {
    self.baseURL = baseURL
    self.project = project
    self.token = token
  }
}

/// ``CloudSandboxes`` over ACS's JSON API.
public struct ACSCloudSandboxes: CloudSandboxes {
  /// The scope a Cloud's identity is delegated with.
  public static let identityScope = "acs:sandbox.identity"

  let configuration: CloudSandboxConfiguration
  let transport: any HTTPTransport
  /// The template a new sandbox is made from, asked each time.
  let template: @Sendable () -> String

  public init(
    configuration: CloudSandboxConfiguration, transport: any HTTPTransport, template: @escaping @Sendable () -> String
  ) {
    self.configuration = configuration
    self.template = template
    self.transport = transport
  }

  private struct Page: Decodable { var items: [CloudSandbox] }
  private struct Delegation: Decodable { var token: String }

  public func sandboxes(of subject: String) async throws -> [CloudSandbox] {
    try await call("GET", "v1/sandbox/sandboxes", query: [URLQueryItem(name: "subject", value: subject)], as: Page.self).items
  }

  public func create(subject: String, delegation: String?) async throws -> CloudSandbox {
    var body: [String: String] = ["template": template(), "subject": subject]
    if let delegation { body["delegation"] = delegation }
    return try await call("POST", "v1/sandbox/sandboxes", body: body, as: CloudSandbox.self)
  }

  public func pause(_ sandbox: String) async throws -> CloudSandbox {
    try await call("POST", "v1/sandbox/sandboxes/\(sandbox)/pause", as: CloudSandbox.self)
  }

  public func resume(_ sandbox: String) async throws -> CloudSandbox {
    try await call("POST", "v1/sandbox/sandboxes/\(sandbox)/resume", as: CloudSandbox.self)
  }

  public func delete(_ sandbox: String) async throws {
    let response = try await send("DELETE", "v1/sandbox/sandboxes/\(sandbox)", query: [], body: nil)
    guard response.status == 404 || (200..<300).contains(response.status) else {
      throw CloudSandboxError.refused(operation: "delete", status: response.status, message: response.message)
    }
  }

  public func delegation(for alightSubject: String) async throws -> String {
    let body: [String: Any] = [
      "subject": alightSubject, "audience": "acs", "scopes": [Self.identityScope],
      "resource": "arn:alight:harmony:\(alightSubject):cloud", "reason": "Harmony Cloud",
    ]
    let data = try JSONSerialization.data(withJSONObject: body)
    let response = try await send("POST", "v1/delegations", query: [], body: data)
    guard (200..<300).contains(response.status) else {
      throw CloudSandboxError.refused(operation: "delegation", status: response.status, message: response.message)
    }
    return try JSONDecoder().decode(Delegation.self, from: response.body).token
  }

  // MARK: Calls

  private func call<Answer: Decodable>(
    _ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: String]? = nil, as: Answer.Type
  ) async throws -> Answer {
    let data = try body.map { try JSONEncoder().encode($0) }
    let response = try await send(method, path, query: query, body: data)
    guard (200..<300).contains(response.status) else {
      throw CloudSandboxError.refused(operation: "\(method) \(path)", status: response.status, message: response.message)
    }
    return try JSONDecoder().decode(Answer.self, from: response.body)
  }

  private struct Answer {
    var status: Int
    var body: Data
    var message: String { String(decoding: body.prefix(512), as: UTF8.self) }
  }

  private func send(_ method: String, _ path: String, query: [URLQueryItem], body: Data?) async throws -> Answer {
    guard
      var components = URLComponents(
        url: configuration.baseURL.appending(path: path), resolvingAgainstBaseURL: false)
    else { throw CloudSandboxError.badAddress(path) }
    components.queryItems = query + [URLQueryItem(name: "project", value: configuration.project)]
    guard let url = components.url else { throw CloudSandboxError.badAddress(path) }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    let response = try await transport.open(request)
    var data = Data()
    for try await chunk in response.body { data.append(chunk) }
    return Answer(status: response.head.status, body: data)
  }
}

/// Why an ACS Sandbox call failed.
public enum CloudSandboxError: Error, CustomStringConvertible, Equatable {
  case refused(operation: String, status: Int, message: String)
  case badAddress(String)
  /// Harmony is not set up to make Cloud computers.
  case notConfigured

  public var description: String {
    switch self {
    case .refused(let operation, let status, let message): "ACS refused \(operation) (\(status)): \(message)"
    case .badAddress(let path): "\(path) is not a valid ACS address"
    case .notConfigured: "This Harmony server has no Cloud computers (HARMONY_CLOUD_ACS_URL is not set)."
    }
  }
}
