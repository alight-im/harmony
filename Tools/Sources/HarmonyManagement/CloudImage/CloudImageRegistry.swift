import Crypto
import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A digest-pinned image in an OCI Distribution registry:
/// `<registry>/<repository>@sha256:<hex>` (Infrastructure: Containers, Images).
public struct PinnedImage: Sendable, Equatable {
  public var registry: String
  public var repository: String
  public var digest: String

  public init(_ reference: String) throws {
    guard let at = reference.range(of: "@sha256:"), let slash = reference.firstIndex(of: "/"), slash < at.lowerBound
    else { throw CloudImageError.notPinned(reference) }
    registry = String(reference[..<slash])
    repository = String(reference[reference.index(after: slash)..<at.lowerBound])
    digest = "sha256:" + reference[at.upperBound...]
    guard digest.count == 71, digest.dropFirst(7).allSatisfy(\.isHexDigit) else { throw CloudImageError.notPinned(reference) }
  }
}

/// Reads a pinned base image anonymously from its registry and pushes the
/// Cloud image to an ACS registry repository; every byte read is checked
/// against its digest.
public struct CloudImageRegistry: Sendable {
  let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  /// The base's `linux/arm64` manifest and configuration.
  public func base(_ image: PinnedImage) async throws -> (manifest: Data, config: Data) {
    let accept = [
      "application/vnd.oci.image.index.v1+json", "application/vnd.oci.image.manifest.v1+json",
      "application/vnd.docker.distribution.manifest.list.v2+json",
      "application/vnd.docker.distribution.manifest.v2+json",
    ].joined(separator: ", ")
    var token: String?
    var manifest = try await pull(image, path: "manifests/\(image.digest)", accept: accept, token: &token)
    guard CloudImageAssembly.digest(manifest) == image.digest else { throw CloudImageError.mismatch(image.digest) }
    let document = try JSONSerialization.jsonObject(with: manifest) as? [String: Any]
    if let entries = document?["manifests"] as? [[String: Any]] {
      guard
        let entry = entries.first(where: {
          let platform = $0["platform"] as? [String: Any]
          return platform?["os"] as? String == "linux" && platform?["architecture"] as? String == "arm64"
        }), let digest = entry["digest"] as? String
      else { throw CloudImageError.wrongPlatform }
      manifest = try await pull(image, path: "manifests/\(digest)", accept: accept, token: &token)
      guard CloudImageAssembly.digest(manifest) == digest else { throw CloudImageError.mismatch(digest) }
    }
    guard let config = (try JSONSerialization.jsonObject(with: manifest) as? [String: Any])?["config"] as? [String: Any],
      let configDigest = config["digest"] as? String
    else { throw CloudImageError.unreadableBase }
    let configData = try await pull(image, path: "blobs/\(configDigest)", accept: "*/*", token: &token)
    guard CloudImageAssembly.digest(configData) == configDigest else { throw CloudImageError.mismatch(configDigest) }
    return (manifest, configData)
  }

  /// Copies the base's layers, then pushes the Cloud layer, configuration and
  /// manifest to `repository` on the ACS control plane at `acs`, tagged `tag`.
  public func push(
    _ image: CloudImageAssembly, base: PinnedImage, to repository: String, tag: String, acs: URL, token: String
  ) async throws {
    var baseToken: String?
    let layers = ((try JSONSerialization.jsonObject(with: image.manifest) as? [String: Any])?["layers"]
      as? [[String: Any]] ?? []).compactMap { $0["digest"] as? String }
    for digest in layers where digest != image.layer.digest {
      let blob = try await pull(base, path: "blobs/\(digest)", accept: "*/*", token: &baseToken)
      guard CloudImageAssembly.digest(blob) == digest else { throw CloudImageError.mismatch(digest) }
      try await put(blob, at: "v1/registry/repositories/\(repository)/blobs/\(digest)", acs: acs, token: token)
    }
    try await put(image.layer.bytes, at: "v1/registry/repositories/\(repository)/blobs/\(image.layer.digest)", acs: acs, token: token)
    try await put(image.config, at: "v1/registry/repositories/\(repository)/blobs/\(CloudImageAssembly.digest(image.config))", acs: acs, token: token)
    try await put(image.manifest, at: "v1/registry/repositories/\(repository)/manifests/\(tag)", acs: acs, token: token,
      type: CloudImageAssembly.manifestType)
  }

  private func pull(_ image: PinnedImage, path: String, accept: String, token: inout String?) async throws -> Data {
    guard let url = URL(string: "https://\(image.registry)/v2/\(image.repository)/\(path)") else {
      throw CloudImageError.notPinned(image.repository)
    }
    var request = URLRequest(url: url)
    request.setValue(accept, forHTTPHeaderField: "Accept")
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    var (data, response) = try await session.data(for: request)
    var status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 401, token == nil, let challenge = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "WWW-Authenticate") {
      token = try await anonymousToken(challenge)
      request.setValue("Bearer \(token ?? "")", forHTTPHeaderField: "Authorization")
      (data, response) = try await session.data(for: request)
      status = (response as? HTTPURLResponse)?.statusCode ?? 0
    }
    guard (200..<300).contains(status) else { throw CloudImageError.registry(path, status) }
    return data
  }

  /// Answers a `Bearer realm=…,service=…,scope=…` challenge anonymously.
  private func anonymousToken(_ challenge: String) async throws -> String {
    var fields: [String: String] = [:]
    for part in challenge.dropFirst("Bearer ".count).split(separator: ",") {
      let pair = part.split(separator: "=", maxSplits: 1)
      guard pair.count == 2 else { continue }
      fields[pair[0].trimmingCharacters(in: .whitespaces)] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
    }
    guard let realm = fields["realm"], var components = URLComponents(string: realm) else {
      throw CloudImageError.registry("the token challenge", 401)
    }
    components.queryItems = ["service", "scope"].compactMap { name in fields[name].map { URLQueryItem(name: name, value: $0) } }
    guard let url = components.url else { throw CloudImageError.registry("the token address", 401) }
    let (data, response) = try await session.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      let token = (answer["token"] ?? answer["access_token"]) as? String
    else { throw CloudImageError.registry("an anonymous token", (response as? HTTPURLResponse)?.statusCode ?? 0) }
    return token
  }

  private func put(_ data: Data, at path: String, acs: URL, token: String, type: String = "application/octet-stream") async throws {
    var request = URLRequest(url: acs.appending(path: path))
    request.httpMethod = "PUT"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue(type, forHTTPHeaderField: "Content-Type")
    let (_, response) = try await session.upload(for: request, from: data)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else { throw CloudImageError.registry(path, status) }
  }
}

/// A file the image adds, from this computer or a download, pinned by its
/// SHA-256: `<path in image>=<local path or https URL>#<sha256 hex>`.
public struct CloudImageInput: Sendable, Equatable {
  public var path: String
  public var source: String
  public var sha256: String?

  public init(_ text: String) throws {
    guard let equals = text.firstIndex(of: "=") else { throw CloudImageInputError.malformed(text) }
    path = String(text[..<equals])
    var rest = String(text[text.index(after: equals)...])
    if let hash = rest.lastIndex(of: "#") {
      sha256 = String(rest[rest.index(after: hash)...]).lowercased()
      rest = String(rest[..<hash])
    }
    source = rest
    guard path.hasPrefix("/"), !source.isEmpty else { throw CloudImageInputError.malformed(text) }
    if source.hasPrefix("https://"), sha256?.count != 64 { throw CloudImageInputError.unpinned(text) }
  }

  /// The file's bytes, checked against its SHA-256 when one is given (always
  /// for a download).
  public func contents(session: URLSession = .shared) async throws -> Data {
    let data: Data
    if source.hasPrefix("https://"), let url = URL(string: source) {
      let (downloaded, response) = try await session.data(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw CloudImageError.registry(source, (response as? HTTPURLResponse)?.statusCode ?? 0)
      }
      data = downloaded
    } else {
      data = try Data(contentsOf: URL(filePath: source))
    }
    if let sha256, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() != sha256 {
      throw CloudImageError.mismatch(source)
    }
    return data
  }
}

/// A malformed `--add`.
public enum CloudImageInputError: Error, CustomStringConvertible, Equatable {
  case malformed(String)
  case unpinned(String)

  public var description: String {
    switch self {
    case .malformed(let text): "\(text) is not <path in image>=<file or https URL>[#sha256]"
    case .unpinned(let text): "\(text) downloads without a SHA-256 to check it against"
    }
  }
}
