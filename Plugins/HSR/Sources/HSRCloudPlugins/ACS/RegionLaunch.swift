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

private func validLaunchTarget(_ target: String, release: String) -> Bool {
  let parts = target.split(separator: "-", omittingEmptySubsequences: false)
  return parts.count == 3 && parts.first?.count == 2
    && parts.dropLast().allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isLowercase } }
    && parts.last?.isEmpty == false
    && parts.last?.allSatisfy { $0.isASCII && $0.isNumber } == true
    && validHex(release, prefix: "r-", digits: 16)
}

private extension HSRACSRegionLaunch {
  var isComplete: Bool {
    validLaunchTarget(region, release: release) && validHex(fingerprint, digits: 64)
      && machine.hasPrefix("acs.\(region).\(role.rawValue).") && zone.hasPrefix(region)
      && types.count == 1 && types.first?.isEmpty == false && rootGiB > 0 && dataGiB > 0
      && spotHourlyUSD.isFinite && spotHourlyUSD > 0
  }
}

extension ACSResourceAction {
  func validateRegionAction(_ request: HSRACSRequest) throws {
    switch self {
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
      tool: "ACS", command: rawValue, reason: "The regional launch response does not match the request. Inspect fleet state before retrying.")
    switch self {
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
