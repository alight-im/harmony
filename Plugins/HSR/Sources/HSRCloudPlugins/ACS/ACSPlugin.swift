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
    _ operation: String, payload: Data, send: (String, HSRACSRequest) throws -> Data
  ) throws -> Data {
    let request = try HSRWire.decode(HSRACSRequest.self, from: payload)
    _ = try validate(operation, request)
    return try send(operation, request)
  }

  /// Enforces the same operation list in the guest and the tunnel. A nil
  /// result selects a native SDK operation handled by the tunnel itself.
  public static func validate(_ operation: String, _ request: HSRACSRequest) throws -> ACSResourceAction? {
    if let region = request.region { _ = try CloudArgument.name(region, "region") }
    switch operation {
    case "fleet.entry":
      guard let operation = request.state, HSRACSEntryAction(rawValue: operation) != nil,
            (request.name == nil) == (request.id == nil),
            [request.name, request.id].compactMap({ $0 }).allSatisfy({ value in
              value.utf8.count == 32 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
            }), request == HSRACSRequest(region: request.region, id: request.id, state: operation, name: request.name) else {
        throw CloudCommandError.invalidArgument(name: "entry", value: "", reason: "choose a shared entry action and both provider IDs or neither")
      }
    case "fleet.transfer":
      guard request == HSRACSRequest(region: request.region) else { throw CloudCommandError.invalidArgument(
        name: "transfer", value: "", reason: "transfer inspection accepts only the region") }
    case "fleet.checkpoint":
      guard let id = request.id, UUID(uuidString: id) != nil,
            request == HSRACSRequest(region: request.region, id: id) else {
        throw CloudCommandError.invalidArgument(name: "transfer", value: "", reason: "use the active transfer ID and region")
      }
    case "fleet.releases.compose":
      guard let sources = request.bootSources else { throw CloudCommandError.missingArgument("bootSources") }
      guard request == HSRACSRequest(region: request.region, bootSources: sources) else {
        throw CloudCommandError.invalidArgument(name: "bootSources", value: "",
          reason: "boot assembly accepts only release IDs and an optional region")
      }
      guard (sources.controlPlane == nil) == (sources.account == nil) else {
        throw CloudCommandError.invalidArgument(name: "bootSources", value: "",
          reason: "use base and instance for a worker or add both controlPlane and account for a controller")
      }
      var releases = [("base", sources.base), ("instance", sources.instance)]
      if let control = sources.controlPlane, let account = sources.account {
        releases += [("controlPlane", control), ("account", account)]
      }
      if let worker = sources.worker { releases.append(("worker", worker)) }
      for (field, release) in releases {
        guard release.utf8.count == 18, release.hasPrefix("r-"),
              release.utf8.dropFirst(2).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
          throw CloudCommandError.invalidArgument(name: field, value: "",
            reason: "a release ID starts with r- followed by 16 lowercase hexadecimal digits")
        }
      }
    case "mail.status": break
    case "mail.bindService":
      _ = try CloudArgument.name(request.id, "service account")
      if let previous = request.previousMailAccount { _ = try CloudArgument.name(previous, "previous service account") }
    case "subscriptions.grant", "subscriptions.revoke":
      _ = try CloudArgument.name(request.id, "personal subject")
      guard request.subscriptionPlan != nil else { throw CloudCommandError.missingArgument("plan") }
      if operation == "subscriptions.grant" {
        _ = try CloudArgument.plain(request.subscriptionExpiry, "expiry")
      } else if request.subscriptionExpiry != nil {
        throw CloudCommandError.invalidArgument(name: "expiry", value: "", reason: "a revocation has no expiry")
      }
    case "status", "health", "rollouts", "logs.page", "rollouts.report", "rollouts.deploy", "fleet.reconcile",
         "certificates.list", "certificates.get", "certificates.register", "certificates.verify",
         "certificates.issue", "certificates.wildcard", "certificates.renew", "certificates.enable", "certificates.pause":
      break
    case "stacks.list", "stacks.show", "stacks.history", "stacks.plan", "stacks.deploy":
      _ = try CloudArgument.name(request.project, "project")
      if operation != "stacks.list" { _ = try CloudArgument.name(request.name, "name") }
    case "apply":
      _ = try CloudArgument.workPath(request.localPath, "spec path")
    case "files.upload", "files.download", "files.share":
      _ = try CloudArgument.name(request.vault, "vault")
      _ = try CloudArgument.urlPath(request.path, "path")
      if operation != "files.share" { _ = try CloudArgument.workPath(request.localPath, "local path") }
    default:
      guard let action = ACSResourceAction(rawValue: operation) else {
        throw CloudCommandError.unsupported(app: "ACS", operation: operation)
      }
      try action.validateRegionAction(request)
      return action
    }
    return nil
  }
}
