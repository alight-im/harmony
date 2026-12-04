#if canImport(ACSSDK) && (os(macOS) || os(Linux))
import ACSResponses
import ACSSDK
import KwiftLog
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
      throw ACSHostError.ownerMismatch
    }
    guard let address = environment["ACS_ADDRESS"], let endpoint = URL(string: address) else {
      throw ACSHostError.missingAddress
    }
    let account = environment["ACS_ACCOUNT"]
    let credential = environment["ACS_TOKEN"]
    guard account == nil || credential == nil else { throw ACSHostError.conflictingCredentials }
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

  /// The host for one request; a computer that cannot run ACS requests says
  /// why, in the log and to the script.
  static func host(workFolder: URL, owner: String) throws -> ACSOperations {
    do {
      return try ACSOperations(workFolder: workFolder, owner: owner)
    } catch let refusal as ACSHostError {
      #log(.error, "this computer cannot run ACS plugin requests", in: .tunnelACS) {
        "code" => refusal.failureMessage.code
        "reason" => refusal.failureMessage.logText
      }
      throw refusal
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
    else { throw ACSHostError.invalidRegion(region) }
    struct Regions: Decodable, Sendable { let items: [HSRACSRegion] }
    let catalog: Regions = try await service(endpoint).read("v1/system/regions")
    guard let entry = catalog.items.first(where: { $0.name == region }),
          let origin = URL(string: entry.controlPlane), origin.scheme == "https"
    else { throw ACSHostError.unknownRegion(region) }
    return origin
  }

  /// Runs one plugin operation. Every failure is logged with the operation
  /// and its precise cause, and reaches the script as ACS's own localized
  /// message (ACSFailureMessage): the control plane's code and reason,
  /// or the local cause. Never a bare status.
  func perform(_ operation: String, payload: Data) async throws -> Data {
    do {
      return try await run(operation, payload: payload)
    } catch is CancellationError {
      #log(.notice, "an ACS plugin operation was cancelled", in: .tunnelACS) { "operation" => operation }
      throw CancellationError()
    } catch {
      let message = ACSFailureMessage(error)
      if message.cancelled {
        #log(.notice, "an ACS plugin operation was cancelled", in: .tunnelACS) { "operation" => operation }
        throw CancellationError()
      }
      #log(.error, "an ACS plugin operation failed", in: .tunnelACS) {
        "operation" => operation
        "endpoint" => endpoint.host ?? endpoint.absoluteString
        "code" => message.code
        "status" => message.status ?? 0
        "reason" => message.logText
      }
      throw ACSPluginFailure(message: message)
    }
  }

  private func run(_ operation: String, payload: Data) async throws -> Data {
    let input = try HSRWire.decode(HSRACSRequest.self, from: payload)
    let origin = try await origin(for: input.region)
    let client = service(origin)
    switch operation {
    case "acs.health": return try await HSRWire.encode(client.status())
    case "acs.status":
      let health = try await client.status()
      let result = try await client.raw("GET", "v1/system/config")
      let config = try checked(result)
      return try HSRWire.encode(HSRACSStatus(healthy: health.ok, configuration: String(decoding: config, as: UTF8.self)))
    case "acs.certificates.list":
      guard let project = input.project, !project.isEmpty else { throw ACSHostError.invalidField("project") }
      let page = try await client.certificates.certificates(in: project, offset: input.offset ?? 0, limit: input.limit ?? 20)
      return try HSRWire.encode(HSRACSCertificatePage(items: page.items.map(Self.summary), nextOffset: page.nextOffset))
    case "acs.certificates.register":
      guard let project = input.project, !project.isEmpty, let name = input.name, !name.isEmpty else {
        throw ACSHostError.invalidField(input.project?.isEmpty == false ? "name" : "project")
      }
      return try await HSRWire.encode(Self.summary(client.certificates.register(name, in: project)))
    case "acs.certificates.get", "acs.certificates.verify", "acs.certificates.issue", "acs.certificates.wildcard",
         "acs.certificates.renew", "acs.certificates.enable", "acs.certificates.pause":
      guard let id = input.id else { throw ACSHostError.invalidField("id") }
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
      default: throw ACSHostError.unknownOperation(operation)
      }
      return try HSRWire.encode(Self.summary(claim))
    case "acs.rollouts": return try await HSRWire.encode(client.rollouts())
    case "acs.rollouts.report":
      guard let component = input.name, let machine = input.id else { throw ACSHostError.invalidField(input.name == nil ? "name" : "id") }
      return try await HSRWire.encode(ReportAnswer(client.report(for: component, on: machine)))
    case "acs.fleet.reconcile":
      guard let instance = input.id, let volume = input.volume, let address = input.address else {
        throw ACSHostError.invalidField(input.id == nil ? "id" : input.volume == nil ? "volume" : "address")
      }
      return try await HSRWire.encode(client.reconcilePlacement(instance: instance, volume: volume, address: address))
    case "acs.rollouts.deploy":
      guard let component = input.name, let release = input.version, let machines = input.machines else {
        throw ACSHostError.invalidField(input.name == nil ? "name" : input.version == nil ? "version" : "machines")
      }
      return try await HSRWire.encode(client.deploy(release, component: component, to: machines))
    case "acs.logs.page":
      guard let stream = input.stream else { throw ACSHostError.invalidField("stream") }
      let page = try await client.logs(stream, after: input.after, limit: input.limit ?? 20, filter: input.filter)
      return try HSRWire.encode(LogPageAnswer(page))
    case "acs.apply":
      guard let path = input.localPath else { throw ACSHostError.invalidField("localPath") }
      let spec = try files.transferInput(path, limit: 4 * 1024 * 1024)
      let result = try await client.apply(spec, dryRun: input.dryRun ?? false, prune: input.prune ?? false)
      return try HSRWire.encode(HSRACSApplyResult(succeeded: result.succeeded, lines: result.lines))
    case "acs.raw":
      guard let method = input.method, let target = input.path, target.hasPrefix("v1/") || target == "health",
            let parts = URLComponents(string: target), parts.fragment == nil else { throw ACSHostError.invalidField("method or path") }
      var query: [String: String] = [:]
      for item in parts.queryItems ?? [] {
        guard !item.name.isEmpty, query[item.name] == nil else { throw ACSHostError.invalidField("query") }
        query[item.name] = item.value ?? ""
      }
      return try await checked(client.raw(method, parts.path, query: query, body: input.body.map { Data($0.utf8) }))
    case "acs.files.upload", "acs.files.download", "acs.files.share":
      guard let vault = input.vault, !vault.contains("/"), let path = input.path else { throw ACSHostError.invalidField(input.vault == nil || input.vault?.contains("/") == true ? "vault" : "path") }
      let root = "v1/storage/vaults/\(vault)"
      if operation == "acs.files.share" {
        struct Link: Decodable, Sendable { let url: String; let expires: Double }
        let link: Link = try await client.write("POST", "\(root)/share/\(path)",
          body: ["ttl": max(60, min(input.ttlSeconds ?? 3600, 7 * 24 * 3600))])
        guard let url = URL(string: link.url, relativeTo: origin)?.absoluteURL,
              url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port else {
          throw ACSHostError.foreignShareLink
        }
        return try HSRWire.encode(HSRACSShareLink(
          url: url.absoluteString, expires: Date(timeIntervalSince1970: link.expires).ISO8601Format()))
      }
      guard let local = input.localPath else { throw ACSHostError.invalidField("localPath") }
      if operation == "acs.files.upload" {
        let bytes = try files.transferInput(local, limit: 32 * 1024 * 1024)
        return try await checked(client.raw("PUT", "\(root)/files/\(path)", body: bytes, contentType: "application/octet-stream"))
      }
      let bytes = try await checked(client.raw("GET", "\(root)/files/\(path)"))
      try Task.checkCancellation()
      try files.writeTransfer(bytes, to: local)
      return try HSRWire.encode(HSRACSDownload(path: local, bytes: bytes.count))
    default: throw ACSHostError.unknownOperation(operation)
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
    guard (200..<300).contains(result.status) else { throw ACSProblem(status: result.status, body: result.data) }
    guard result.data.count <= 32 * 1024 * 1024 else { throw ACSHostError.answerTooLarge(result.data.count) }
    return result.data
  }
}

/// A failed ACS plugin operation, as the script reads it: ACS's localized
/// message with its status and code.
struct ACSPluginFailure: LocalizedError {
  let message: ACSFailureMessage
  var errorDescription: String? { message.textWithCode }
}

/// Why this computer cannot run an ACS plugin request, one case per cause.
enum ACSHostError: LocalizedError, ACSDescribedFailure {
  /// The plugin's Harmony owner is not the account ACS_HARMONY_OWNER names.
  case ownerMismatch
  /// ACS_ADDRESS is unset or not a URL.
  case missingAddress
  /// Both ACS_ACCOUNT and ACS_TOKEN are set; only one may be.
  case conflictingCredentials
  /// Neither an Alight account nor a token is configured.
  case signedOut
  /// A request field is missing or malformed: which.
  case invalidField(String)
  /// The operation is not one this host performs.
  case unknownOperation(String)
  /// The region name is malformed.
  case invalidRegion(String)
  /// The control plane publishes no such region.
  case unknownRegion(String)
  /// A share link points away from the control plane.
  case foreignShareLink
  /// An answer is larger than the host passes on.
  case answerTooLarge(Int)

  var failureMessage: ACSFailureMessage {
    switch self {
    case .ownerMismatch:
      ACSFailureMessage(title: "ACS not enabled for this account",
                        reason: "this computer runs ACS requests only for the Harmony account in ACS_HARMONY_OWNER",
                        advice: "Set ACS_HARMONY_OWNER to your account on this computer's tunnel.", code: "host.owner")
    case .missingAddress:
      ACSFailureMessage(title: "No control plane configured", reason: "ACS_ADDRESS is unset or not an address",
                        advice: "Set ACS_ADDRESS to the control plane's HTTPS address on this computer's tunnel.", code: "host.address")
    case .conflictingCredentials:
      ACSFailureMessage(title: "Two ACS credentials configured", reason: "both ACS_ACCOUNT and ACS_TOKEN are set",
                        advice: "Keep only one of them on this computer's tunnel.", code: "host.credentials")
    case .signedOut:
      ACSFailureMessage(title: "Not signed in to ACS", reason: "neither ACS_ACCOUNT nor ACS_TOKEN is set",
                        advice: "Sign this computer in (acs login) and set ACS_ACCOUNT, or set ACS_TOKEN.", code: "host.signed-out")
    case .invalidField(let field):
      ACSFailureMessage(title: "Invalid ACS request", reason: "the request's \(field) is missing or malformed",
                        advice: "Correct the call's arguments and retry.", code: "host.field")
    case .unknownOperation(let operation):
      ACSFailureMessage(title: "Unknown ACS operation", reason: "this computer does not perform \(operation)",
                        advice: "Update Harmony's tunnel on this computer.", code: "host.operation")
    case .invalidRegion(let region):
      ACSFailureMessage(title: "Invalid region", reason: "\(ACSSanitizer.clean(region, limit: 64)) is not a region name",
                        advice: "Use a name from HSRACS.regions().", code: "host.region")
    case .unknownRegion(let region):
      ACSFailureMessage(title: "Unknown region", reason: "the control plane publishes no HTTPS region \(region)",
                        advice: "Use a name from HSRACS.regions().", code: "host.region-unknown")
    case .foreignShareLink:
      ACSFailureMessage(title: "Unexpected share link", reason: "the control plane answered a link to another origin",
                        advice: "Report it to the ACS operators.", code: "host.share-link")
    case .answerTooLarge(let size):
      ACSFailureMessage(title: "Answer too large", reason: "the answer holds \(size) bytes, more than the 32 MiB the host passes on",
                        advice: "Ask for less at once (a smaller page or a filter).", code: "host.too-large")
    }
  }

  var errorDescription: String? { failureMessage.textWithCode }
}

extension LogSubsystem {
  /// The tunnel's ACS plugin host: every failed ACS operation.
  static let tunnelACS: Self = "harmony.tunnel.acs"
}
#endif
