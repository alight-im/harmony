import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

private func validHex(_ value: String, prefix: String = "", digits: Int) -> Bool {
  value.hasPrefix(prefix) && value.utf8.count == prefix.utf8.count + digits
    && value.dropFirst(prefix.count).allSatisfy { "0123456789abcdef".contains($0) }
}

private func validOperationID(_ value: String) -> Bool {
  let parts = value.split(separator: "-", omittingEmptySubsequences: false)
  return parts.count == 3 && parts[0] == "fop" && validHex(String(parts[1]), digits: 8)
    && validHex(String(parts[2]), digits: 3)
}

private func validRegion(_ target: String) -> Bool {
  let parts = target.split(separator: "-", omittingEmptySubsequences: false)
  return target.utf8.count <= 32 && parts.count == 3 && parts.first?.count == 2
    && parts.dropLast().allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isLowercase } }
    && parts.last?.isEmpty == false
    && parts.last?.allSatisfy { $0.isASCII && $0.isNumber } == true
}

private func validLaunchTarget(_ target: String, release: String) -> Bool {
  validRegion(target) && validHex(release, prefix: "r-", digits: 16)
}

private extension HSRACSRegionLaunch {
  var isComplete: Bool {
    validLaunchTarget(region, release: release) && validHex(releaseDigest, digits: 64)
      && release == "r-" + String(releaseDigest.prefix(16)) && validHex(fingerprint, digits: 64)
      && machine.hasPrefix("acs.\(region).\(role.rawValue).") && zone.hasPrefix(region)
      && types.count == 1 && types.first?.isEmpty == false && rootGiB > 0 && dataGiB > 0
      && spotHourlyUSD.isFinite && spotHourlyUSD > 0
  }
}

private struct BootPublication: Decodable {
  let release: String
  let keys: [String]
}

extension ACSResourceAction {
  func validateRegionAction(_ request: HSRACSRequest) throws {
    switch self {
    case .publishPeerBoot:
      guard let peer = request.region, validRegion(peer), let target = request.id, target != peer,
            let release = request.version, validLaunchTarget(target, release: release),
            request == HSRACSRequest(region: peer, id: target, version: release) else {
        throw CloudCommandError.missingArgument("distinct peer and target regions and a verified controller release")
      }
    case .promoteRollout:
      guard let component = request.name, ["control-plane", "account", "agent", "mesh", "instance", "tunnel"].contains(component),
            let release = request.version, validHex(release, prefix: "r-", digits: 16),
            let machines = request.machines, !machines.isEmpty, Set(machines).count == machines.count,
            machines.allSatisfy({ !$0.isEmpty }), request.promote == true,
            request == HSRACSRequest(region: request.region, name: component, version: release, machines: machines, promote: true) else {
        throw CloudCommandError.missingArgument("component, release, distinct machines and explicit promotion approval")
      }
    case .prepareRegion:
      guard let target = request.id, validRegion(target),
            request.image.map({ validHex($0, prefix: "ami-", digits: 17) }) ?? true,
            (request.zone == nil) == (request.name == nil),
            [request.zone, request.name].compactMap({ $0 }).allSatisfy({ validHex($0, digits: 32) }),
            request == HSRACSRequest(region: request.region, id: target, name: request.name,
                                     image: request.image, zone: request.zone) else {
        throw CloudCommandError.invalidArgument(name: "region preparation", value: "",
          reason: "choose a target, an optional image and either both provider IDs or neither")
      }
    case .planRegionLaunch:
      guard request.launchRole != nil, let target = request.id, let release = request.version,
            validLaunchTarget(target, release: release) else {
        throw CloudCommandError.missingArgument("target region, role and verified release ID")
      }
    case .launchRegion:
      guard request.launchPlan?.isComplete == true, request.promote == true else {
        throw CloudCommandError.missingArgument("reviewed launch plan and explicit promotion approval")
      }
    case .fleetOperation:
      guard let id = request.id, validOperationID(id) else {
        throw CloudCommandError.missingArgument("fleet operation ID beginning with fop-")
      }
    default: break
    }
  }

  #if !os(WASI)
  func performRegionAction(_ request: HSRACSRequest, acs: ACSSession) async throws -> Data {
    try validateRegionAction(request)
    let mismatch = CloudCommandError.unexpectedOutput(
      tool: "ACS", command: rawValue, reason: "The fleet response does not match the request. Inspect fleet state before retrying.")
    switch self {
    case .publishPeerBoot:
      guard let target = request.id, let release = request.version else { throw CloudCommandError.missingArgument("target and release") }
      let reply = try await acs.decode(BootPublication.self, "POST", "v1/fleet/boot-scripts/\(target)",
        body: ["roles": .list(["control-plane"]), "recovery": .boolean(false), "release": .string(release)])
      guard reply.release == release, reply.keys.count == 1, let key = reply.keys.first,
            ["staging", "production"].contains(where: { key == "environments/\($0)/boot/\(target)-control-plane.kten" }) else {
        throw mismatch
      }
      return try HSRWire.encode(key)
    case .promoteRollout:
      guard let component = request.name, let release = request.version, let machines = request.machines else {
        throw CloudCommandError.missingArgument("component, release and machines")
      }
      let rollout = try await acs.decode(HSRACSRollout.self, "PUT", "v1/fleet/rollouts/\(component)",
        body: ["release": .string(release), "machines": .list(machines), "promote": .boolean(true)])
      guard rollout.component == component, rollout.release == release, rollout.machines == machines else { throw mismatch }
      return try HSRWire.encode(rollout)
    case .prepareRegion:
      guard let target = request.id else { throw CloudCommandError.missingArgument("target") }
      var fields: [String: ACSBodyValue] = [:]
      fields["image"] = request.image.map(ACSBodyValue.string)
      fields["zone"] = request.zone.map(ACSBodyValue.string)
      fields["account"] = request.name.map(ACSBodyValue.string)
      let prepared = try await acs.decode(HSRACSRegionPreparation.self, "POST", "v1/fleet/regions/\(target)/prepare", body: fields)
      guard prepared.region == target, prepared.zone.hasPrefix(target), prepared.zone.count == target.count + 1,
            prepared.zone.last?.isASCII == true, prepared.zone.last?.isLowercase == true,
            validHex(prepared.image, prefix: "ami-", digits: 17), request.image == nil || prepared.image == request.image,
            prepared.control == "\(target).alight.im", prepared.account == "account-\(target).alight.im" else {
        throw CloudCommandError.unexpectedOutput(tool: "ACS", command: rawValue,
          reason: "Verify the production controller. The preparation response describes a different region or image.")
      }
      return try HSRWire.encode(prepared)
    case .planRegionLaunch:
      guard let target = request.id, let release = request.version, let role = request.launchRole else {
        throw CloudCommandError.missingArgument("target region, release and role")
      }
      let plan = try await acs.decode(HSRACSRegionLaunch.self, "GET", "v1/fleet/regions/\(target)/first-launch",
                                      query: ["role": role.rawValue, "release": release])
      guard plan.isComplete, plan.region == target, plan.role == role, plan.release == release else { throw mismatch }
      return try HSRWire.encode(plan)
    case .launchRegion:
      guard let plan = request.launchPlan else { throw CloudCommandError.missingArgument("reviewed launch plan") }
      let operation = try await acs.decode(
        HSRACSFleetOperation.self, "POST", "v1/fleet/regions/\(plan.region)/first-launch",
        body: ["role": .string(plan.role.rawValue), "release": .string(plan.release),
               "fingerprint": .string(plan.fingerprint), "promote": .boolean(true)])
      guard validOperationID(operation.id), operation.kind == "launch-region",
            operation.target == plan.machine else { throw mismatch }
      return try HSRWire.encode(operation)
    case .fleetOperation:
      guard let id = request.id else { throw CloudCommandError.missingArgument("fleet operation ID") }
      let operation = try await acs.decode(HSRACSFleetOperation.self, "GET", "v1/fleet/operations/\(id)")
      guard operation.id == id else { throw mismatch }
      return try HSRWire.encode(operation)
    default: throw CloudCommandError.unsupported(app: "ACS", operation: rawValue)
    }
  }
  #endif
}
