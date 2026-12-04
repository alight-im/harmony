import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// Translates the ACS script API into requests to the trusted host SDK.
/// Credentials and the control-plane origin never cross this interface.
public enum ACSPlugin {
  /// Returns a typed result encoded for HSR's host ABI.
  public static func handle(
    _ operation: String, payload: Data, send: @escaping (String, HSRACSRequest) throws -> Data
  ) throws -> Data {
    let request = try HSRWire.decode(HSRACSRequest.self, from: payload)
    let acs = try ACSSession(region: request.region, send: send)
    func answer<Value: Encodable>(_ value: Value) throws -> Data { try HSRWire.encode(value) }
    func id(_ name: String = "id") throws -> String { try CloudArgument.name(request.id, name) }

    switch operation {
    case "whoami": return try answer(acs.decode(HSRACSIdentity.self, "GET", "v1/iam/whoami"))
    case "status", "health", "rollouts", "logs.page", "rollouts.report", "rollouts.deploy", "fleet.reconcile",
         "certificates.list", "certificates.get", "certificates.register", "certificates.verify",
         "certificates.issue", "certificates.wildcard", "certificates.renew", "certificates.enable", "certificates.pause":
      return try send(operation, request)
    case "regions": return try answer(acs.items(HSRACSRegion.self, "v1/system/regions"))
    case "call": return try answer(rawCall(request, acs))
    case "apply":
      _ = try CloudArgument.workPath(request.localPath, "spec path")
      return try send(operation, request)

    case "instances.list":
      let instances = try acs.items(HSRACSInstance.self, "v1/compute/instances")
      return try answer(instances.filter {
        (request.project == nil || $0.project == request.project) && (request.state == nil || $0.state == request.state)
      })
    case "instances.get": return try answer(acs.decode(HSRACSInstance.self, "GET", "v1/compute/instances/\(id())"))
    case "instances.launch": return try answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances", body: launchBody(request)))
    case "instances.start": return try answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances/\(id())/start"))
    case "instances.stop": return try answer(acs.decode(HSRACSInstance.self, "POST", "v1/compute/instances/\(id())/stop"))
    case "instances.terminate":
      let instance = try id()
      _ = try acs.call("DELETE", "v1/compute/instances/\(instance)")
      return try answer(HSRACSDeleted(id: instance))
    case "instances.console":
      return try answer(acs.call("GET", "v1/compute/instances/\(id())/console"))
    case "hosts.list": return try answer(acs.items(HSRACSHost.self, "v1/compute/hosts"))

    case "functions.list":
      return try answer(acs.items(HSRACSFunction.self, "v1/workers/functions").filter {
        request.project == nil || $0.project == request.project
      })
    case "functions.get": return try answer(acs.decode(HSRACSFunction.self, "GET", "v1/workers/functions/\(id())"))
    case "functions.publish":
      let body: [String: ACSBodyValue] = request.code.map { ["code": .string($0)] } ?? [:]
      return try answer(acs.decode(HSRACSFunction.self, "POST", "v1/workers/functions/\(id())/versions", body: body))
    case "functions.deploy":
      guard let version = request.version.flatMap(Int.init) else { throw CloudCommandError.missingArgument("a version number") }
      return try answer(acs.decode(HSRACSFunction.self, "POST", "v1/workers/functions/\(id())/deploy", body: ["version": .integer(version)]))
    case "functions.invoke":
      var query = "sync=true&wait=\(max(0, min(request.waitSeconds ?? 30, 900)))"
      if let version = request.version { query += "&version=\(CloudArgument.query(try CloudArgument.name(version, "version")))" }
      let path = "v1/workers/functions/\(try id())/invoke?\(query)"
      let text = try acs.call("POST", path, body: Data((request.payload ?? "").utf8))
      return try answer(ACSOutput.decode(HSRACSInvocation.self, from: text, command: "call POST \(path)"))
    case "invocations.list":
      let limit = max(1, min(request.limit ?? 50, 1000))
      var query = "limit=\(request.function == nil ? limit : 1000)"
      if let state = request.state { query += "&state=\(CloudArgument.query(try CloudArgument.name(state, "state")))" }
      let invocations = try acs.items(HSRACSInvocation.self, "v1/workers/invocations?\(query)")
      return try answer(Array(invocations.filter { request.function == nil || $0.function == request.function }.prefix(limit)))
    case "logs.streams":
      let text = try acs.call("GET", "v1/logs")
      return try answer(ACSOutput.decode([HSRACSLogStream].self, from: text, command: "call GET v1/logs"))
    case "logs.read":
      let group = try CloudArgument.name(request.group, "group")
      let stream = try CloudArgument.urlPath(request.stream, "stream")
      var query = "tail=\(max(1, min(request.tail ?? 200, 5000)))"
      if let filter = request.filter, !filter.isEmpty { query += "&filter=\(CloudArgument.query(filter))" }
      return try answer(ACSOutput.lines(acs.call("GET", "v1/logs/\(group)/\(stream)?\(query)")))

    case "vaults.list":
      return try answer(acs.items(HSRACSVault.self, "v1/storage/vaults").filter {
        request.project == nil || $0.project == request.project
      })
    case "files.list":
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path", allowEmpty: true)
      return try answer(acs.items(HSRACSFileEntry.self, "v1/storage/vaults/\(vault)/files?path=\(CloudArgument.query(path))"))
    case "files.upload", "files.download", "files.share":
      _ = try CloudArgument.name(request.vault, "vault")
      _ = try CloudArgument.urlPath(request.path, "path")
      if operation != "files.share" { _ = try CloudArgument.workPath(request.localPath, "local path") }
      return try send(operation, request)
    case "files.read":
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path")
      return try answer(acs.call("GET", "v1/storage/vaults/\(vault)/files/\(path)"))

    case "databases.list":
      return try answer(acs.items(HSRACSDatabase.self, "v1/db/clusters").filter {
        request.project == nil || $0.project == request.project
      })
    case "databases.get": return try answer(acs.decode(HSRACSDatabase.self, "GET", "v1/db/clusters/\(id())"))
    case "secrets.list":
      return try answer(acs.items(HSRACSSecret.self, "v1/secrets").filter {
        request.project == nil || $0.project == request.project
      })
    case "secrets.put": return try answer(putSecret(request, acs))
    case "secrets.reveal":
      return try answer(acs.call("GET", "v1/secrets/\(id())/value"))

    case "dns.zones": return try answer(acs.items(HSRACSZone.self, "v1/dns/zones"))
    case "dns.records":
      return try answer(acs.items(HSRACSRecord.self, "v1/dns/zones/\(try CloudArgument.name(request.zone, "zone"))/records"))
    case "dns.create":
      let zone = try CloudArgument.name(request.zone, "zone")
      var body: [String: ACSBodyValue] = [
        "name": .string(try CloudArgument.plain(request.name, "name")),
        "type": .string(try CloudArgument.name(request.recordType, "type")),
        "value": .string(try CloudArgument.plain(request.value, "value")), "ttl": .integer(request.ttl ?? 30),
      ]
      body["aux"] = .integer(0)
      return try answer(acs.decode(HSRACSRecord.self, "POST", "v1/dns/zones/\(zone)/records", body: body))
    case "dns.delete":
      let record = try id()
      _ = try acs.call("DELETE", "v1/dns/records/\(record)")
      return try answer(HSRACSDeleted(id: record))
    case "alarms.list": return try answer(acs.items(HSRACSAlarm.self, "v1/metrics/alarms"))

    case "iam.users": return try answer(acs.items(HSRACSUser.self, "v1/iam/users"))
    case "iam.keys": return try answer(acs.items(HSRACSAPIKey.self, "v1/iam/api-keys"))
    case "iam.createKey":
      var body: [String: ACSBodyValue] = [
        "name": .string(try CloudArgument.plain(request.name, "name")),
        "principal": .string(try CloudArgument.plain(request.principal, "principal")),
      ]
      if let ttl = request.ttlSeconds { body["ttlSeconds"] = .integer(ttl) }
      return try answer(acs.decode(HSRACSCreatedAPIKey.self, "POST", "v1/iam/api-keys", body: body))
    case "iam.policies": return try answer(acs.items(HSRACSPolicy.self, "v1/iam/policies"))
    case "audit":
      var query = "offset=\(max(0, request.offset ?? 0))&limit=\(max(1, min(request.limit ?? 50, 1000)))"
      if let principal = request.principal { query += "&principal=\(CloudArgument.query(principal))" }
      if let action = request.action { query += "&action=\(CloudArgument.query(action))" }
      return try answer(acs.items(HSRACSAuditEvent.self, "v1/iam/audit?\(query)"))
    default:
      throw CloudCommandError.unsupported(app: "ACS", operation: operation)
    }
  }

  private static func rawCall(_ request: HSRACSRequest, _ acs: ACSSession) throws -> String {
    let method = try CloudArgument.plain(request.method, "method").uppercased()
    guard ["GET", "POST", "PUT", "PATCH", "DELETE"].contains(method) else {
      throw CloudCommandError.invalidArgument(name: "method", value: method, reason: "use GET, POST, PUT, PATCH or DELETE")
    }
    let target = try CloudArgument.plain(request.path, "path")
    let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
    _ = try CloudArgument.urlPath(path, "path")
    guard !target.unicodeScalars.contains(" ") else {
      throw CloudCommandError.invalidArgument(name: "path", value: target, reason: "percent-encode spaces")
    }
    return try acs.call(method, target, body: request.body.map { Data($0.utf8) })
  }

  private static func launchBody(_ request: HSRACSRequest) throws -> [String: ACSBodyValue] {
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

  private static func putSecret(_ request: HSRACSRequest, _ acs: ACSSession) throws -> HSRACSSecret {
    let name = try CloudArgument.plain(request.name, "name")
    guard let value = request.value else { throw CloudCommandError.missingArgument("a value") }
    let existing = try acs.items(HSRACSSecret.self, "v1/secrets").first {
      $0.name == name && (request.project == nil || $0.project == request.project)
    }
    if let existing {
      return try acs.decode(HSRACSSecret.self, "POST", "v1/secrets/\(try CloudArgument.name(existing.id, "secret id"))/versions", body: ["value": .string(value)])
    }
    var body: [String: ACSBodyValue] = ["name": .string(name), "value": .string(value)]
    if let project = request.project { body["project"] = .string(project) }
    return try acs.decode(HSRACSSecret.self, "POST", "v1/secrets", body: body)
  }
}
