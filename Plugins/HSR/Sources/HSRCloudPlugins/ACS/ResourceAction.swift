import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Operations for which the tunnel constructs the control-plane request.
/// Only the operation name and typed resource arguments cross the plugin boundary.
public enum ACSResourceAction: String, Sendable {
  case whoami
  case regions
  case publishPeerBoot = "fleet.publishPeerBoot"
  case promoteRollout = "rollouts.promote"
  case prepareRegion = "fleet.prepareRegion"
  case planRegionLaunch = "fleet.planRegionLaunch"
  case launchRegion = "fleet.launchRegion"
  case fleetOperation = "fleet.operation"
  case instancesList = "instances.list"
  case instancesGet = "instances.get"
  case instancesStatus = "instances.status"
  case instancesLaunch = "instances.launch"
  case instancesStart = "instances.start"
  case instancesStop = "instances.stop"
  case instancesTerminate = "instances.terminate"
  case instancesConsole = "instances.console"
  case hostsList = "hosts.list"
  case functionsList = "functions.list"
  case functionsGet = "functions.get"
  case functionsPublish = "functions.publish"
  case functionsDeploy = "functions.deploy"
  case functionsInvoke = "functions.invoke"
  case invocationsList = "invocations.list"
  case logsStreams = "logs.streams"
  case logsRead = "logs.read"
  case queuesList = "queues.list"
  case vaultsList = "vaults.list"
  case filesList = "files.list"
  case filesRead = "files.read"
  case databasesList = "databases.list"
  case databasesGet = "databases.get"
  case secretsList = "secrets.list"
  case secretsPut = "secrets.put"
  case secretsReveal = "secrets.reveal"
  case dnsZones = "dns.zones"
  case dnsRecords = "dns.records"
  case dnsCreate = "dns.create"
  case dnsDelete = "dns.delete"
  case metricsLatest = "metrics.latest"
  case alarmsList = "alarms.list"
  case iamUsers = "iam.users"
  case iamKeys = "iam.keys"
  case iamCreateKey = "iam.createKey"
  case createCairnRepository = "repositories.create"
  case deleteCairnRepository = "repositories.delete"
  case iamPolicies = "iam.policies"
  case audit

  func metricSelection(_ request: HSRACSRequest) throws -> (resource: String, series: String) {
    guard let id = request.id, let name = request.name,
          request == HSRACSRequest(region: request.region, id: id, name: name),
          (3...128).contains(id.utf8.count), id.hasPrefix("h-") || id.hasPrefix("i-"),
          id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
          (1...128).contains(name.utf8.count),
          name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }) else {
      throw CloudCommandError.missingArgument("one host or instance ID and one exact metric series name")
    }
    return (id.hasPrefix("h-") ? "host/\(id)" : "instance/\(id)", name)
  }


  #if !os(WASI)
  /// Executes the selected operation on the host's authenticated SDK.
  /// The transport receives the route, query and body chosen here.
  public func perform(
    _ request: HSRACSRequest,
    using send: @escaping @Sendable (String, String, [String: String], Data?) async throws -> Data
  ) async throws -> Data {
    let acs = ACSSession(operation: rawValue, send: send)
    func answer<Value: Encodable>(_ value: Value) throws -> Data { try HSRWire.encode(value) }
    func id(_ name: String = "id") throws -> String { try CloudArgument.name(request.id, name) }

    switch self {
    case .publishPeerBoot, .promoteRollout, .prepareRegion, .planRegionLaunch, .launchRegion, .fleetOperation:
      return try await performRegionAction(request, acs: acs)
    case .metricsLatest:
      struct Record: Decodable {
        let id: String
        let series: [String: [HSRACSMetricSample]]
      }
      let selection = try metricSelection(request)
      let record = try await acs.decode(Record.self, "GET", "v1/metrics/\(selection.resource)")
      guard record.id == selection.resource,
            let sample = record.series[selection.series]?.max(by: { $0.at < $1.at }) else {
        throw CloudCommandError.unexpectedOutput(tool: "ACS", command: rawValue,
          reason: "No matching sample. Check the region, machine and metric series.")
      }
      return try answer(sample)
    case .whoami: return try await answer(acs.decode(HSRACSIdentity.self, "GET", "v1/iam/whoami"))
    case .regions: return try await answer(acs.items(HSRACSRegion.self, "v1/system/regions"))
    case .instancesList:
      let instances = try await acs.items(HSRACSInstance.self, "v1/compute/instances")
      return try answer(instances.filter {
        (request.project == nil || $0.project == request.project) && (request.state == nil || $0.state == request.state)
      })
    case .instancesGet: return try await answer(acs.decode(HSRACSInstance.self, "GET", "v1/compute/instances/\(id())"))
    case .instancesStatus:
      _ = try ACSPlugin.validate(rawValue, request)
      let instance = try id()
      let result = try await acs.decode(HSRACSInstanceStatus.self, "GET", "v1/compute/instances/\(instance)/status")
      guard result.instanceId == instance else {
        throw CloudCommandError.unexpectedOutput(tool: "ACS", command: rawValue, reason: "Check the selected instance and region.")
      }
      return try answer(result)
    case .instancesLaunch: return try await answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances", body: launchBody(request)))
    case .instancesStart: return try await answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances/\(id())/start"))
    case .instancesStop: return try await answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances/\(id())/stop"))
    case .instancesTerminate:
      let instance = try id()
      _ = try await acs.text("DELETE", "v1/compute/instances/\(instance)")
      return try answer(HSRACSDeleted(id: instance))
    case .instancesConsole:
      return try await answer(acs.text("GET", "v1/compute/instances/\(id())/console"))
    case .hostsList: return try await answer(acs.items(HSRACSHost.self, "v1/compute/hosts"))

    case .functionsList:
      return try await answer(acs.items(HSRACSFunction.self, "v1/workers/functions").filter {
        request.project == nil || $0.project == request.project
      })
    case .functionsGet: return try await answer(acs.decode(HSRACSFunction.self, "GET", "v1/workers/functions/\(id())"))
    case .functionsPublish:
      let body: [String: ACSBodyValue] = request.code.map { ["code": .string($0)] } ?? [:]
      return try await answer(acs.decode(HSRACSFunction.self, "POST", "v1/workers/functions/\(id())/versions", body: body))
    case .functionsDeploy:
      guard let version = request.version.flatMap(Int.init) else { throw CloudCommandError.missingArgument("a version number") }
      return try await answer(acs.decode(HSRACSFunction.self, "POST", "v1/workers/functions/\(id())/deploy", body: ["version": .integer(version)]))
    case .functionsInvoke:
      var query = ["sync": "true", "wait": String(max(0, min(request.waitSeconds ?? 30, 900)))]
      if let version = request.version { query["version"] = try CloudArgument.name(version, "version") }
      let path = "v1/workers/functions/\(try id())/invoke"
      let text = try await acs.text("POST", path, query: query, body: Data((request.payload ?? "").utf8))
      return try answer(ACSOutput.decode(HSRACSInvocation.self, from: text, command: rawValue))
    case .invocationsList:
      let limit = max(1, min(request.limit ?? 50, 1000))
      var query = ["limit": String(request.function == nil ? limit : 1000)]
      if let state = request.state { query["state"] = try CloudArgument.name(state, "state") }
      let invocations = try await acs.items(HSRACSInvocation.self, "v1/workers/invocations", query: query)
      return try answer(Array(invocations.filter { request.function == nil || $0.function == request.function }.prefix(limit)))
    case .logsStreams:
      return try await answer(acs.decode([HSRACSLogStream].self, "GET", "v1/logs"))
    case .logsRead:
      let group = try CloudArgument.name(request.group, "group")
      let stream = try CloudArgument.urlPath(request.stream, "stream")
      var query = ["tail": String(max(1, min(request.tail ?? 200, 5000)))]
      if let filter = request.filter, !filter.isEmpty { query["filter"] = filter }
      return try await answer(ACSOutput.lines(acs.text("GET", "v1/logs/\(group)/\(stream)", query: query)))

    case .queuesList:
      let query = ["offset": String(max(0, request.offset ?? 0)), "limit": String(max(1, min(request.limit ?? 20, 1000)))]
      return try await answer(acs.decode(HSRACSQueuePage.self, "GET", "v1/queues", query: query))
    case .vaultsList:
      return try await answer(acs.items(HSRACSVault.self, "v1/storage/vaults").filter {
        request.project == nil || $0.project == request.project
      })
    case .filesList:
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path", allowEmpty: true)
      return try await answer(acs.items(HSRACSFileEntry.self, "v1/storage/vaults/\(vault)/files", query: ["path": path]))
    case .filesRead:
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path")
      return try await answer(acs.text("GET", "v1/storage/vaults/\(vault)/files/\(path)"))

    case .databasesList:
      return try await answer(acs.items(HSRACSDatabase.self, "v1/db/clusters").filter {
        request.project == nil || $0.project == request.project
      })
    case .databasesGet: return try await answer(acs.decode(HSRACSDatabase.self, "GET", "v1/db/clusters/\(id())"))
    case .secretsList:
      return try await answer(acs.items(HSRACSSecret.self, "v1/secrets").filter {
        request.project == nil || $0.project == request.project
      })
    case .secretsPut: return try await answer(putSecret(request, acs))
    case .secretsReveal:
      return try await answer(acs.text("GET", "v1/secrets/\(id())/value"))

    case .dnsZones: return try await answer(acs.items(HSRACSZone.self, "v1/dns/zones"))
    case .dnsRecords:
      return try await answer(acs.items(HSRACSRecord.self, "v1/dns/zones/\(try CloudArgument.name(request.zone, "zone"))/records"))
    case .dnsCreate:
      let zone = try CloudArgument.name(request.zone, "zone")
      var body: [String: ACSBodyValue] = [
        "name": .string(try CloudArgument.plain(request.name, "name")),
        "type": .string(try CloudArgument.name(request.recordType, "type")),
        "value": .string(try CloudArgument.plain(request.value, "value")), "ttl": .integer(request.ttl ?? 30),
      ]
      body["aux"] = .integer(0)
      return try await answer(acs.decode(HSRACSRecord.self, "POST", "v1/dns/zones/\(zone)/records", body: body))
    case .dnsDelete:
      let record = try id()
      _ = try await acs.text("DELETE", "v1/dns/records/\(record)")
      return try answer(HSRACSDeleted(id: record))
    case .alarmsList: return try await answer(acs.items(HSRACSAlarm.self, "v1/metrics/alarms"))

    case .createCairnRepository, .deleteCairnRepository:
      let organization = try id("organization")
      guard organization != ".", organization != "..", organization.utf8.count <= 80,
            let name = request.name, !name.isEmpty, name.utf8.count <= 100, !name.hasPrefix("."),
            name.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
              || (97...122).contains($0) || "-_.".utf8.contains($0) }),
            request == HSRACSRequest(region: request.region, id: organization, name: name) else {
        throw CloudCommandError.invalidArgument(name: "repository", value: "",
          reason: "select one organization and a repository name using letters, digits, -, _ or .")
      }
      if self == .deleteCairnRepository {
        _ = try await acs.text("DELETE", "v1/cairn/repositories/\(organization)/\(name)")
        return try answer(HSRACSDeleted(id: name))
      }
      let creation = try await acs.decode(HSRACSCairnCreation.self, "POST", "v1/cairn/repositories",
        body: ["organization": .string(organization), "name": .string(name)])
      guard creation.repository.name == name, !creation.repository.organization.isEmpty,
            creation.repository.arn == "arn:acs:cairn::\(creation.repository.organization):repo/\(name)",
            creation.owned || creation.warning?.isEmpty == false else {
        throw CloudCommandError.unexpectedOutput(tool: "ACS", command: rawValue,
          reason: "Check the repository and its owner before retrying.")
      }
      return try answer(creation)
    case .iamUsers: return try await answer(acs.items(HSRACSUser.self, "v1/iam/users"))
    case .iamKeys: return try await answer(acs.items(HSRACSAPIKey.self, "v1/iam/api-keys"))
    case .iamCreateKey:
      var body: [String: ACSBodyValue] = [
        "name": .string(try CloudArgument.plain(request.name, "name")),
        "principal": .string(try CloudArgument.plain(request.principal, "principal")),
      ]
      if let ttl = request.ttlSeconds { body["ttlSeconds"] = .integer(ttl) }
      return try await answer(acs.decode(HSRACSCreatedAPIKey.self, "POST", "v1/iam/api-keys", body: body))
    case .iamPolicies: return try await answer(acs.items(HSRACSPolicy.self, "v1/iam/policies"))
    case .audit:
      var query = ["offset": String(max(0, request.offset ?? 0)), "limit": String(max(1, min(request.limit ?? 50, 1000)))]
      if let principal = request.principal { query["principal"] = principal }
      if let action = request.action { query["action"] = action }
      return try await answer(acs.items(HSRACSAuditEvent.self, "v1/iam/audit", query: query))
    }
  }

  private func launchBody(_ request: HSRACSRequest) throws -> [String: ACSBodyValue] {
    var body: [String: ACSBodyValue] = [
      "name": .string(try CloudArgument.plain(request.name, "name")),
      "project": .string(try CloudArgument.name(request.project, "project")),
    ]
    let strings: [(String, String?)] = [
      ("image", request.image), ("instanceType", request.instanceType), ("network", request.network),
      ("subnet", request.subnet), ("userData", request.userData),
    ]
    for (key, value) in strings { if let value { body[key] = .string(value) } }
    let numbers: [(String, Int?)] = [("cpus", request.cpus), ("memoryMib", request.memoryMib), ("bootGib", request.bootGib)]
    for (key, value) in numbers { if let value, value > 0 { body[key] = .integer(value) } }
    if let tags = request.tags { body["tags"] = .strings(tags) }
    return body
  }

  private func putSecret(_ request: HSRACSRequest, _ acs: ACSSession) async throws -> HSRACSSecret {
    let name = try CloudArgument.plain(request.name, "name")
    guard let value = request.value else { throw CloudCommandError.missingArgument("a value") }
    let existing = try await acs.items(HSRACSSecret.self, "v1/secrets").first {
      $0.name == name && (request.project == nil || $0.project == request.project)
    }
    if let existing {
      return try await acs.decode(HSRACSSecret.self, "POST", "v1/secrets/\(try CloudArgument.name(existing.id, "secret id"))/versions", body: ["value": .string(value)])
    }
    var body: [String: ACSBodyValue] = ["name": .string(name), "value": .string(value)]
    if let project = request.project { body["project"] = .string(project) }
    return try await acs.decode(HSRACSSecret.self, "POST", "v1/secrets", body: body)
  }
  #endif
}
