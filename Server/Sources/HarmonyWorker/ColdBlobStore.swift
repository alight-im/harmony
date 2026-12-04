import AI
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif
import HarmonyCore
import KwiftDB

/// Immutable blob store backing Harmony's cold-archived conversations.
///
/// Implementations store content-addressed binary snapshots under keys of the
/// form `cold/<owner>/<conversation>/<sha256>.bin`.
public protocol ColdBlobStore: Sendable {
  /// Writes immutable snapshot bytes at `key`.
  func put(_ data: Data, key: String) async throws
  /// Reads snapshot bytes previously written at `key`.
  func get(_ key: String) async throws -> Data
  /// Removes the blob at `key` if present.
  func delete(_ key: String) async throws
}

/// Errors thrown by ``ColdBlobStore`` implementations.
public enum ColdBlobStoreError: Error, Sendable, CustomStringConvertible {
  case notFound(String)
  case invalidKey(String)
  case httpFailure(status: Int, operation: String, key: String)

  public var description: String {
    switch self {
    case .notFound(let key): "cold blob not found: \(key)"
    case .invalidKey(let key): "invalid cold blob key: \(key)"
    case .httpFailure(let status, let operation, let key):
      "ACS vault \(operation) for \(key) failed with HTTP \(status)"
    }
  }
}

/// Local `FileStore`-backed cold blob store, used when ACS Storage Vault
/// credentials are not configured (local development, tests, standalone boxes).
public struct FileStoreColdBlobStore: ColdBlobStore {
  private let store: any FileStore

  public init(store: any FileStore) {
    self.store = store
  }

  public func put(_ data: Data, key: String) async throws {
    let fileKey = try validatedKey(key)
    let stream = AsyncThrowingStream<Data, any Error> { continuation in
      continuation.yield(data)
      continuation.finish()
    }
    _ = try await store.put(stream, forKey: fileKey)
  }

  public func get(_ key: String) async throws -> Data {
    let fileKey = try validatedKey(key)
    guard try await store.metadata(of: fileKey) != nil else {
      throw ColdBlobStoreError.notFound(key)
    }
    let chunks = try await store.get(fileKey)
    var buffer = Data()
    for try await chunk in chunks {
      buffer.append(chunk)
    }
    return buffer
  }

  public func delete(_ key: String) async throws {
    let fileKey = try validatedKey(key)
    try await store.delete(fileKey)
  }

  private func validatedKey(_ key: String) throws -> FileKey {
    do {
      return try FileKey(key)
    } catch {
      throw ColdBlobStoreError.invalidKey(key)
    }
  }
}

/// Configuration for storing Harmony's cold conversation blobs in an ACS
/// Storage Vault (`ACS_VAULT_URL`, `ACS_VAULT_ID`, `ACS_VAULT_TOKEN`).
public struct ACSVaultConfiguration: Sendable, Equatable {
  /// Base URL of the ACS storage API (e.g. `https://acs.alight.im`).
  public var baseURL: URL
  /// Target ACS Storage Vault identifier.
  public var vaultID: String
  /// Bearer token authorized for vault object read/write.
  public var token: String
  /// Storage lifecycle tier passed on upload (default `"cold"`).
  public var tier: String

  public init(baseURL: URL, vaultID: String, token: String, tier: String = "cold") {
    self.baseURL = baseURL
    self.vaultID = vaultID
    self.token = token
    self.tier = tier
  }
}

/// ACS Storage Vault-backed cold blob store.
///
/// Writes immutable, content-addressed conversation snapshots into an ACS
/// Storage Vault (`PUT /v1/storage/vaults/<vaultID>/files/<key>`) so
/// inactive conversations leave KwiftDB and live in low-cost cold object storage.
public struct ACSVaultColdBlobStore: ColdBlobStore {
  private let configuration: ACSVaultConfiguration
  private let transport: any HTTPTransport

  public init(configuration: ACSVaultConfiguration, transport: any HTTPTransport) {
    self.configuration = configuration
    self.transport = transport
  }

  public func put(_ data: Data, key: String) async throws {
    let url = try objectURL(for: key, segment: "files")
    var request = URLRequest(url: url)
    request.httpMethod = "PUT"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    request.httpBody = data
    let response = try await transport.open(request)
    guard (200 ..< 300).contains(response.head.status) else {
      throw ColdBlobStoreError.httpFailure(status: response.head.status, operation: "PUT", key: key)
    }
    if !configuration.tier.isEmpty, configuration.tier != "standard" {
      let tierURL = try objectURL(for: key, segment: "tier")
      var tierRequest = URLRequest(url: tierURL)
      tierRequest.httpMethod = "POST"
      tierRequest.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
      tierRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
      tierRequest.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
      tierRequest.httpBody = Data("{\"tier\":\"\(configuration.tier)\"}".utf8)
      let tierResponse = try await transport.open(tierRequest)
      guard (200 ..< 300).contains(tierResponse.head.status) else {
        throw ColdBlobStoreError.httpFailure(status: tierResponse.head.status, operation: "TIER", key: key)
      }
    }
  }

  public func get(_ key: String) async throws -> Data {
    let url = try objectURL(for: key, segment: "files")
    var request = URLRequest(url: url)
    request.httpMethod = "GET"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    if response.head.status == 404 {
      throw ColdBlobStoreError.notFound(key)
    }
    guard (200 ..< 300).contains(response.head.status) else {
      throw ColdBlobStoreError.httpFailure(status: response.head.status, operation: "GET", key: key)
    }
    var buffer = Data()
    for try await chunk in response.body {
      buffer.append(chunk)
    }
    return buffer
  }

  public func delete(_ key: String) async throws {
    let url = try objectURL(for: key, segment: "files")
    var request = URLRequest(url: url)
    request.httpMethod = "DELETE"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    if response.head.status == 404 { return }
    guard (200 ..< 300).contains(response.head.status) else {
      throw ColdBlobStoreError.httpFailure(status: response.head.status, operation: "DELETE", key: key)
    }
  }

  private func objectURL(for key: String, segment: String) throws -> URL {
    let parts = key.split(separator: "/", omittingEmptySubsequences: false)
    guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
      throw ColdBlobStoreError.invalidKey(key)
    }
    var url = configuration.baseURL
      .appending(path: "v1")
      .appending(path: "storage")
      .appending(path: "vaults")
      .appending(path: configuration.vaultID)
      .appending(path: segment)
    for part in parts {
      url = url.appending(path: String(part))
    }
    return url
  }
}
