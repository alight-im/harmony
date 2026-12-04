import AI
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif
import HarmonyCore

/// ACS Storage Vault-backed `FileStore` for Harmony attachments and app files.
///
/// Stores objects at `v1/storage/vaults/<vaultID>/files/<key>` so attachments
/// live in S3-backed ACS object storage rather than consuming local EBS space.
public struct ACSVaultFileStore: FileStore {
  private let configuration: ACSVaultConfiguration
  private let transport: any HTTPTransport

  public init(configuration: ACSVaultConfiguration, transport: any HTTPTransport) {
    self.configuration = configuration
    self.transport = transport
  }

  @discardableResult
  public func put<Chunks: AsyncSequence>(_ chunks: Chunks, forKey key: FileKey) async throws -> FileMetadata
  where Chunks.Element == Data, Chunks.Failure == any Error {
    var payload = Data()
    for try await chunk in chunks {
      payload.append(chunk)
    }
    var request = URLRequest(url: objectURL(for: key, segment: "files"))
    request.httpMethod = "PUT"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    request.httpBody = payload
    let response = try await transport.open(request)
    guard (200 ..< 300).contains(response.head.status) else {
      throw FileStoreError.backend("ACS vault PUT for \(key.text) failed with HTTP \(response.head.status)")
    }
    return FileMetadata(size: Int64(payload.count))
  }

  public func get(_ key: FileKey) async throws -> AsyncThrowingStream<Data, any Error> {
    var request = URLRequest(url: objectURL(for: key, segment: "files"))
    request.httpMethod = "GET"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    if response.head.status == 404 {
      throw FileStoreError.notFound(key)
    }
    guard (200 ..< 300).contains(response.head.status) else {
      throw FileStoreError.backend("ACS vault GET for \(key.text) failed with HTTP \(response.head.status)")
    }
    return response.body
  }

  public func metadata(of key: FileKey) async throws -> FileMetadata? {
    var request = URLRequest(url: objectURL(for: key, segment: "versions"))
    request.httpMethod = "GET"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    if response.head.status == 404 { return nil }
    guard (200 ..< 300).contains(response.head.status) else {
      throw FileStoreError.backend("ACS vault versions lookup for \(key.text) failed with HTTP \(response.head.status)")
    }
    var body = Data()
    for try await chunk in response.body {
      body.append(chunk)
    }
    struct VersionEntry: Decodable {
      var version: Int
      var size: Int64
    }
    struct VersionList: Decodable {
      var items: [VersionEntry]
    }
    let decoded = try JSONDecoder().decode(VersionList.self, from: body)
    guard let latest = decoded.items.max(by: { $0.version < $1.version }) else { return nil }
    return FileMetadata(size: latest.size)
  }

  public func delete(_ key: FileKey) async throws {
    var request = URLRequest(url: objectURL(for: key, segment: "files"))
    request.httpMethod = "DELETE"
    request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
    request.setValue("harmony-server/1.0", forHTTPHeaderField: "User-Agent")
    let response = try await transport.open(request)
    if response.head.status == 404 { return }
    guard (200 ..< 300).contains(response.head.status) else {
      throw FileStoreError.backend("ACS vault DELETE for \(key.text) failed with HTTP \(response.head.status)")
    }
  }

  private func objectURL(for key: FileKey, segment: String) -> URL {
    var url = configuration.baseURL
      .appending(path: "v1")
      .appending(path: "storage")
      .appending(path: "vaults")
      .appending(path: configuration.vaultID)
      .appending(path: segment)
    for part in key.text.split(separator: "/") {
      url = url.appending(path: String(part))
    }
    return url
  }
}
