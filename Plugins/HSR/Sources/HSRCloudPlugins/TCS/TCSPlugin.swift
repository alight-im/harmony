import Foundation
import HarmonyHSR

/// The TCS App's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): turns
/// each `HSRTCS` operation into `tcs` CLI processes and their output into
/// the typed values the script decodes. `run` runs one process on the host;
/// the plugin passes `HSRProcess.run`, tests a stub with recorded output.
public enum TCSPlugin {
  /// Answers `operation` for the `HSRTCSRequest` in `payload`, as JSON.
  public static func handle(
    _ operation: String, payload: Data, run: @escaping (CloudCommand) throws -> HSRCommandResult
  ) throws -> Data {
    let request = try JSONDecoder().decode(HSRTCSRequest.self, from: payload)
    var tcs = TCSSession(region: request.region, run: run)
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    func answer<Value: Encodable>(_ value: Value) throws -> Data { try encoder.encode(value) }
    func id(_ name: String = "id") throws -> String { try CloudArgument.name(request.id, name) }

    switch operation {
    case "whoami": return try answer(tcs.decode(HSRTCSIdentity.self, "GET", "v1/iam/whoami"))
    case "status": return try answer(status(&tcs))
    case "regions": return try answer(tcs.items(HSRTCSRegion.self, "v1/system/regions"))
    case "call": return try answer(rawCall(request, &tcs))
    case "apply": return try answer(apply(request, &tcs))

    case "instances.list":
      let instances = try tcs.items(HSRTCSInstance.self, "v1/compute/instances")
      return try answer(instances.filter {
        (request.project == nil || $0.project == request.project) && (request.state == nil || $0.state == request.state)
      })
    case "instances.get": return try answer(tcs.decode(HSRTCSInstance.self, "GET", "v1/compute/instances/\(id())"))
    case "instances.launch": return try answer(tcs.decode(HSRTCSInstance.self, "POST", "v1/compute/instances", body: launchBody(request)))
    case "instances.start": return try answer(tcs.decode(HSRTCSInstance.self, "POST", "v1/compute/instances/\(id())/start"))
    case "instances.stop": return try answer(tcs.decode(HSRTCSInstance.self, "POST", "v1/compute/instances/\(id())/stop"))
    case "instances.terminate":
      let instance = try id()
      _ = try tcs.call("DELETE", "v1/compute/instances/\(instance)")
      return try answer(HSRTCSDeleted(id: instance))
    case "instances.console":
      let text = try tcs.output(["console", try id()])
      return try answer(text.hasSuffix("\n") ? String(text.dropLast()) : text)
    case "hosts.list": return try answer(tcs.items(HSRTCSHost.self, "v1/compute/hosts"))

    case "functions.list":
      return try answer(tcs.items(HSRTCSFunction.self, "v1/workers/functions").filter {
        request.project == nil || $0.project == request.project
      })
    case "functions.get": return try answer(tcs.decode(HSRTCSFunction.self, "GET", "v1/workers/functions/\(id())"))
    case "functions.publish":
      let body: [String: Any] = request.code.map { ["code": $0] } ?? [:]
      return try answer(tcs.decode(HSRTCSFunction.self, "POST", "v1/workers/functions/\(id())/versions", body: body))
    case "functions.deploy":
      guard let version = request.version.flatMap(Int.init) else { throw CloudCommandError.missingArgument("a version number") }
      return try answer(tcs.decode(HSRTCSFunction.self, "POST", "v1/workers/functions/\(id())/deploy", body: ["version": version]))
    case "functions.invoke":
      var query = "sync=true&wait=\(max(0, min(request.waitSeconds ?? 30, 900)))"
      if let version = request.version { query += "&version=\(CloudArgument.query(try CloudArgument.name(version, "version")))" }
      let path = "v1/workers/functions/\(try id())/invoke?\(query)"
      let text = try tcs.call("POST", path, body: Data((request.payload ?? "").utf8))
      return try answer(TCSOutput.decode(HSRTCSInvocation.self, from: text, command: "call POST \(path)"))
    case "invocations.list":
      let limit = max(1, min(request.limit ?? 50, 1000))
      var query = "limit=\(request.function == nil ? limit : 1000)"
      if let state = request.state { query += "&state=\(CloudArgument.query(try CloudArgument.name(state, "state")))" }
      let invocations = try tcs.items(HSRTCSInvocation.self, "v1/workers/invocations?\(query)")
      return try answer(Array(invocations.filter { request.function == nil || $0.function == request.function }.prefix(limit)))
    case "logs.streams":
      let text = try tcs.call("GET", "v1/logs")
      return try answer(TCSOutput.decode([HSRTCSLogStream].self, from: text, command: "call GET v1/logs"))
    case "logs.read":
      let group = try CloudArgument.name(request.group, "group")
      let stream = try CloudArgument.urlPath(request.stream, "stream")
      var query = "tail=\(max(1, min(request.tail ?? 200, 5000)))"
      if let filter = request.filter, !filter.isEmpty { query += "&filter=\(CloudArgument.query(filter))" }
      return try answer(TCSOutput.lines(tcs.call("GET", "v1/logs/\(group)/\(stream)?\(query)")))

    case "vaults.list":
      return try answer(tcs.items(HSRTCSVault.self, "v1/storage/vaults").filter {
        request.project == nil || $0.project == request.project
      })
    case "files.list":
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path", allowEmpty: true)
      return try answer(tcs.items(HSRTCSFileEntry.self, "v1/storage/vaults/\(vault)/files?path=\(CloudArgument.query(path))"))
    case "files.upload":
      let vault = try CloudArgument.name(request.vault, "vault")
      let path = try CloudArgument.urlPath(request.path, "path")
      let text = try tcs.output(["upload", vault, path, try CloudArgument.workPath(request.localPath, "local path")])
      return try answer(TCSOutput.decode(HSRTCSFile.self, from: text, command: "upload \(vault) \(path)"))
    case "files.download": return try answer(download(request, &tcs))
    case "files.read":
      let text = try tcs.output(["cat", try CloudArgument.name(request.vault, "vault"), try CloudArgument.urlPath(request.path, "path")])
      return try answer(text.hasSuffix("\n") ? String(text.dropLast()) : text)
    case "files.share": return try answer(share(request, &tcs))

    case "databases.list":
      return try answer(tcs.items(HSRTCSDatabase.self, "v1/db/clusters").filter {
        request.project == nil || $0.project == request.project
      })
    case "databases.get": return try answer(tcs.decode(HSRTCSDatabase.self, "GET", "v1/db/clusters/\(id())"))
    case "secrets.list":
      return try answer(tcs.items(HSRTCSSecret.self, "v1/secrets").filter {
        request.project == nil || $0.project == request.project
      })
    case "secrets.put": return try answer(putSecret(request, &tcs))
    case "secrets.reveal":
      let text = try tcs.output(["unseal", try id()])
      return try answer(text.hasSuffix("\n") ? String(text.dropLast()) : text)

    case "dns.zones": return try answer(tcs.items(HSRTCSZone.self, "v1/dns/zones"))
    case "dns.records":
      return try answer(tcs.items(HSRTCSRecord.self, "v1/dns/zones/\(try CloudArgument.name(request.zone, "zone"))/records"))
    case "dns.create":
      let zone = try CloudArgument.name(request.zone, "zone")
      var body: [String: Any] = [
        "name": try CloudArgument.plain(request.name, "name"), "type": try CloudArgument.name(request.recordType, "type"),
        "value": try CloudArgument.plain(request.value, "value"), "ttl": request.ttl ?? 30,
      ]
      body["aux"] = 0
      return try answer(tcs.decode(HSRTCSRecord.self, "POST", "v1/dns/zones/\(zone)/records", body: body))
    case "dns.delete":
      let record = try id()
      _ = try tcs.call("DELETE", "v1/dns/records/\(record)")
      return try answer(HSRTCSDeleted(id: record))
    case "alarms.list": return try answer(tcs.items(HSRTCSAlarm.self, "v1/metrics/alarms"))

    case "iam.users": return try answer(tcs.items(HSRTCSUser.self, "v1/iam/users"))
    case "iam.keys": return try answer(tcs.items(HSRTCSAPIKey.self, "v1/iam/api-keys"))
    case "iam.createKey":
      var body: [String: Any] = [
        "name": try CloudArgument.plain(request.name, "name"), "principal": try CloudArgument.plain(request.principal, "principal"),
      ]
      if let ttl = request.ttlSeconds { body["ttlSeconds"] = ttl }
      return try answer(tcs.decode(HSRTCSCreatedAPIKey.self, "POST", "v1/iam/api-keys", body: body))
    case "iam.policies": return try answer(tcs.items(HSRTCSPolicy.self, "v1/iam/policies"))
    case "audit":
      var query = "offset=\(max(0, request.offset ?? 0))&limit=\(max(1, min(request.limit ?? 50, 1000)))"
      if let principal = request.principal { query += "&principal=\(CloudArgument.query(principal))" }
      if let action = request.action { query += "&action=\(CloudArgument.query(action))" }
      return try answer(tcs.items(HSRTCSAuditEvent.self, "v1/iam/audit?\(query)"))
    default:
      throw CloudCommandError.unsupported(app: "TCS", operation: operation)
    }
  }

  /// `tcs status`: `health <code>` and the advertised configuration. An
  /// unreachable or unhealthy control plane is an answer, not an error.
  private static func status(_ tcs: inout TCSSession) throws -> HSRTCSStatus {
    do {
      let text = try tcs.output(["status"])
      let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
      let healthy = lines.first.map { $0.trimmingCharacters(in: .whitespaces) == "health 200" } ?? false
      return HSRTCSStatus(healthy: healthy, configuration: lines.count > 1 ? String(lines[1]).trimmingCharacters(in: .whitespacesAndNewlines) : "")
    } catch CloudCommandError.failed(_, _, _, let output) {
      return HSRTCSStatus(healthy: false, configuration: output.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  private static func rawCall(_ request: HSRTCSRequest, _ tcs: inout TCSSession) throws -> String {
    let method = try CloudArgument.plain(request.method, "method").uppercased()
    guard ["GET", "POST", "PUT", "PATCH", "DELETE"].contains(method) else {
      throw CloudCommandError.invalidArgument(name: "method", value: method, reason: "use GET, POST, PUT, PATCH or DELETE")
    }
    let target = try CloudArgument.plain(request.path, "path")
    let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
    _ = try CloudArgument.urlPath(path, "path")
    guard !target.contains(" ") else {
      throw CloudCommandError.invalidArgument(name: "path", value: target, reason: "percent-encode spaces")
    }
    return try tcs.call(method, target, body: request.body.map { Data($0.utf8) })
  }

  private static func apply(_ request: HSRTCSRequest, _ tcs: inout TCSSession) throws -> HSRTCSApplyResult {
    var arguments = ["apply", "-f", try CloudArgument.workPath(request.localPath, "spec path")]
    if request.dryRun == true { arguments.append("--dry-run") }
    if request.prune == true { arguments.append("--prune") }
    do {
      return HSRTCSApplyResult(succeeded: true, lines: TCSOutput.lines(try tcs.output(arguments)))
    } catch CloudCommandError.failed(_, _, 1, let output) {
      // Exit 1 is a finished apply with failed resources; 2 is a usage error.
      return HSRTCSApplyResult(succeeded: false, lines: TCSOutput.lines(output))
    }
  }

  private static func launchBody(_ request: HSRTCSRequest) throws -> [String: Any] {
    var body: [String: Any] = [
      "name": try CloudArgument.plain(request.name, "name"), "project": try CloudArgument.name(request.project, "project"),
    ]
    let strings: [(String, String?)] = [
      ("image", request.image), ("instanceType", request.instanceType), ("network", request.network),
      ("subnet", request.subnet), ("userData", request.userData),
    ]
    for (key, value) in strings { if let value { body[key] = value } }
    let numbers: [(String, Int?)] = [("cpus", request.cpus), ("memoryMib", request.memoryMib), ("bootGib", request.bootGib)]
    for (key, value) in numbers { if let value, value > 0 { body[key] = value } }
    if let tags = request.tags { body["tags"] = tags }
    return body
  }

  /// `tcs download` prints `wrote <n> bytes to <file>`.
  private static func download(_ request: HSRTCSRequest, _ tcs: inout TCSSession) throws -> HSRTCSDownload {
    let local = try CloudArgument.workPath(request.localPath, "local path")
    let text = try tcs.output([
      "download", try CloudArgument.name(request.vault, "vault"), try CloudArgument.urlPath(request.path, "path"), local,
    ])
    let words = text.split(separator: " ")
    guard words.count >= 3, words[0] == "wrote", let bytes = Int(words[1]) else {
      throw CloudCommandError.unexpectedOutput(tool: "tcs", command: "download", reason: "\"\(text.prefix(200))\"")
    }
    return HSRTCSDownload(path: local, bytes: bytes)
  }

  /// `tcs share` prints `<url>  (expires <date>)`.
  private static func share(_ request: HSRTCSRequest, _ tcs: inout TCSSession) throws -> HSRTCSShareLink {
    let ttl = max(60, min(request.ttlSeconds ?? 3600, 7 * 24 * 3600))
    let text = try tcs.output([
      "share", try CloudArgument.name(request.vault, "vault"), try CloudArgument.urlPath(request.path, "path"),
      "--ttl", String(ttl),
    ]).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let gap = text.range(of: "  (expires "), text.hasSuffix(")") else {
      throw CloudCommandError.unexpectedOutput(tool: "tcs", command: "share", reason: "\"\(text.prefix(200))\"")
    }
    return HSRTCSShareLink(url: String(text[..<gap.lowerBound]), expires: String(text[gap.upperBound...].dropLast()))
  }

  /// A new version of the project's secret `name`, or a new secret. The
  /// value rides in the body, on standard input.
  private static func putSecret(_ request: HSRTCSRequest, _ tcs: inout TCSSession) throws -> HSRTCSSecret {
    let name = try CloudArgument.plain(request.name, "name")
    guard let value = request.value else { throw CloudCommandError.missingArgument("a value") }
    let existing = try tcs.items(HSRTCSSecret.self, "v1/secrets").first {
      $0.name == name && (request.project == nil || $0.project == request.project)
    }
    if let existing {
      return try tcs.decode(HSRTCSSecret.self, "POST", "v1/secrets/\(try CloudArgument.name(existing.id, "secret id"))/versions", body: ["value": value])
    }
    var body: [String: Any] = ["name": name, "value": value]
    if let project = request.project { body["project"] = project }
    return try tcs.decode(HSRTCSSecret.self, "POST", "v1/secrets", body: body)
  }
}
