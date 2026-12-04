#if canImport(ACSSDK) && (os(macOS) || os(Linux))
import ACSSDK
#if canImport(AlightAccountSessions)
import AlightAccountSessions
import AlightAccountOutsiderFramework
#endif
import Foundation
import HarmonyHSR

/// Handles the enabled ACS plugin's requests on this computer. The guest
/// never chooses an origin or supplies authentication headers.
struct ACSOperations: Sendable {
  #if canImport(AlightAccountSessions)
  private static let accounts = AlightAccountSessions()
  #endif
  let endpoint: URL
  let files: HSRFileSystem
  let service: @Sendable (URL) -> ACS

  init(workFolder: URL, owner: String, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
    guard !owner.isEmpty, environment["ACS_HARMONY_OWNER"] == owner else {
      throw ACSHostError.signedOut
    }
    guard let address = environment["ACS_ADDRESS"], let endpoint = URL(string: address) else {
      throw ACSHostError.missingAddress
    }
    let account = environment["ACS_ACCOUNT"]
    let credential = environment["ACS_TOKEN"]
    guard account == nil || credential == nil else { throw ACSHostError.invalidRequest }
    self.init(endpoint: endpoint, workFolder: workFolder) { origin in
      ACS(endpoint: origin) {
        #if canImport(AlightAccountSessions)
        if let account {
          return try await Self.accounts.cloudSession(for: account, at: origin).token
        }
        #endif
        guard let credential else { throw ACSHostError.signedOut }
        return credential
      }
    }
  }

  init(endpoint: URL, workFolder: URL, service: @escaping @Sendable (URL) -> ACS) {
    self.endpoint = endpoint
    self.files = HSRFileSystem(root: workFolder)
    self.service = service
  }

  /// Resolves named regions only through the host's authenticated catalog.
  private func origin(for region: String?) async throws -> URL {
    guard let region else { return endpoint }
    guard !region.isEmpty, region.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) })
    else { throw ACSHostError.invalidRequest }
    struct Regions: Decodable, Sendable { let items: [HSRACSRegion] }
    let catalog: Regions = try await service(endpoint).read("v1/system/regions")
    guard let entry = catalog.items.first(where: { $0.name == region }),
          let origin = URL(string: entry.controlPlane), origin.scheme == "https"
    else { throw ACSHostError.unknownRegion }
    return origin
  }

  func perform(_ operation: String, payload: Data) async throws -> Data {
    let input = try JSONDecoder().decode(HSRACSRequest.self, from: payload)
    let origin = try await origin(for: input.region)
    let client = service(origin)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    switch operation {
    case "acs.health": return try await encoder.encode(client.status())
    case "acs.status":
      let health = try await client.status()
      let result = try await client.raw("GET", "v1/system/config")
      let config = try checked(result)
      return try encoder.encode(HSRACSStatus(healthy: health.ok, configuration: String(decoding: config, as: UTF8.self)))
    case "acs.certificates.list":
      guard let project = input.project, !project.isEmpty else { throw ACSHostError.invalidRequest }
      let page = try await client.certificates.certificates(in: project, offset: input.offset ?? 0, limit: input.limit ?? 20)
      return try encoder.encode(HSRACSCertificatePage(items: page.items.map(Self.summary), nextOffset: page.nextOffset))
    case "acs.certificates.register":
      guard let project = input.project, !project.isEmpty, let name = input.name, !name.isEmpty else {
        throw ACSHostError.invalidRequest
      }
      return try await encoder.encode(Self.summary(client.certificates.register(name, in: project)))
    case "acs.certificates.get", "acs.certificates.verify", "acs.certificates.issue", "acs.certificates.wildcard",
         "acs.certificates.renew", "acs.certificates.enable", "acs.certificates.pause":
      guard let id = input.id else { throw ACSHostError.invalidRequest }
      let center = client.certificates
      let claim: DomainCertificate
      switch operation {
      case "acs.certificates.get": claim = try await center.certificate(for: id)
      case "acs.certificates.verify": claim = try await center.verify(id)
      case "acs.certificates.issue": claim = try await center.issue(for: id)
      case "acs.certificates.wildcard": claim = try await center.issue(for: id, coverage: .includingSubdomains)
      case "acs.certificates.renew": claim = try await center.renew(id)
      case "acs.certificates.enable": claim = try await center.setAutomaticRenewal(true, for: id)
      case "acs.certificates.pause": claim = try await center.setAutomaticRenewal(false, for: id)
      default: throw ACSHostError.invalidRequest
      }
      return try encoder.encode(Self.summary(claim))
    case "acs.rollouts": return try await encoder.encode(client.rollouts())
    case "acs.rollouts.report":
      guard let component = input.name, let machine = input.id else { throw ACSHostError.invalidRequest }
      return try await encoder.encode(client.report(for: component, on: machine))
    case "acs.fleet.reconcile":
      guard let instance = input.id, let volume = input.volume, let address = input.address else {
        throw ACSHostError.invalidRequest
      }
      return try await encoder.encode(client.reconcilePlacement(instance: instance, volume: volume, address: address))
    case "acs.rollouts.deploy":
      guard let component = input.name, let release = input.version, let machines = input.machines else {
        throw ACSHostError.invalidRequest
      }
      return try await encoder.encode(client.deploy(release, component: component, to: machines))
    case "acs.logs.page":
      guard let stream = input.stream else { throw ACSHostError.invalidRequest }
      let page = try await client.logs(stream, after: input.after, limit: input.limit ?? 20, filter: input.filter)
      return try encoder.encode(page)
    case "acs.apply":
      guard let path = input.localPath else { throw ACSHostError.invalidRequest }
      let spec = try files.transferInput(path, limit: 4 * 1024 * 1024)
      let result = try await client.apply(spec, dryRun: input.dryRun ?? false, prune: input.prune ?? false)
      return try encoder.encode(HSRACSApplyResult(succeeded: result.succeeded, lines: result.lines))
    case "acs.raw":
      guard let method = input.method, let target = input.path, target.hasPrefix("v1/") || target == "health",
            let parts = URLComponents(string: target), parts.fragment == nil else { throw ACSHostError.invalidRequest }
      var query: [String: String] = [:]
      for item in parts.queryItems ?? [] {
        guard !item.name.isEmpty, query[item.name] == nil else { throw ACSHostError.invalidRequest }
        query[item.name] = item.value ?? ""
      }
      return try await checked(client.raw(method, parts.path, query: query, body: input.body.map { Data($0.utf8) }))
    case "acs.files.upload", "acs.files.download", "acs.files.share":
      guard let vault = input.vault, !vault.contains("/"), let path = input.path else { throw ACSHostError.invalidRequest }
      let root = "v1/storage/vaults/\(vault)"
      if operation == "acs.files.share" {
        struct Link: Decodable, Sendable { let url: String; let expires: Double }
        let link: Link = try await client.write("POST", "\(root)/share/\(path)",
          body: ["ttl": max(60, min(input.ttlSeconds ?? 3600, 7 * 24 * 3600))])
        guard let url = URL(string: link.url, relativeTo: origin)?.absoluteURL,
              url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port else {
          throw ACSHostError.invalidRequest
        }
        return try encoder.encode(HSRACSShareLink(
          url: url.absoluteString, expires: Date(timeIntervalSince1970: link.expires).ISO8601Format()))
      }
      guard let local = input.localPath else { throw ACSHostError.invalidRequest }
      if operation == "acs.files.upload" {
        let bytes = try files.transferInput(local, limit: 32 * 1024 * 1024)
        return try await checked(client.raw("PUT", "\(root)/files/\(path)", body: bytes, contentType: "application/octet-stream"))
      }
      let bytes = try await checked(client.raw("GET", "\(root)/files/\(path)"))
      try Task.checkCancellation()
      try files.writeTransfer(bytes, to: local)
      return try encoder.encode(HSRACSDownload(path: local, bytes: bytes.count))
    default: throw ACSHostError.invalidRequest
    }
  }

  private static func summary(_ claim: DomainCertificate) -> HSRACSCertificate {
    let state: HSRACSCertificate.State
    var proofName: String?
    var proofValue: String?
    switch claim.status() {
    case let .awaitingVerification(name, value):
      state = .awaitingVerification
      proofName = name
      proofValue = value
    case .readyForIssuance: state = .readyForIssuance
    case .active: state = .active
    case .expiring: state = .expiring
    case .expired: state = .expired
    case .unknownExpiry: state = .unknownExpiry
    case .renewalFailed: state = .renewalFailed
    }
    return HSRACSCertificate(id: claim.id, name: claim.name, project: claim.project, state: state,
      expires: claim.expirationDate?.timeIntervalSince1970, renews: claim.renewalDate?.timeIntervalSince1970,
      proofName: proofName, proofValue: proofValue)
  }

  private func checked(_ result: (status: Int, data: Data)) throws -> Data {
    guard (200..<300).contains(result.status) else { throw ACSHostError.refused(result.status) }
    guard result.data.count <= 32 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
    return result.data
  }
}

private enum ACSHostError: LocalizedError {
  case missingAddress, signedOut, invalidRequest, unknownRegion
  case refused(Int)

  var errorDescription: String? {
    switch self {
    case .missingAddress: "The host has no ACS control plane configured."
    case .signedOut: "The host has no ACS credential."
    case .invalidRequest: "Invalid ACS capability request."
    case .unknownRegion: "The requested ACS region is unavailable."
    case .refused(let status): "ACS refused the request (HTTP \(status))."
    }
  }
}
#endif
