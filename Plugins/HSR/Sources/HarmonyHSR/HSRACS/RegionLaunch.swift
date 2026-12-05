/// The first machine in one role of a new region.
public enum HSRACSLaunchRole: String, Sendable, Codable {
  case controlPlane = "control-plane"
  case worker
}

/// A single Spot quote with its exact release and disk sizes.
public struct HSRACSRegionLaunch: Codable, Equatable, Sendable {
  public let region: String
  public let role: HSRACSLaunchRole
  public let release: String
  public let machine: String
  public let zone: String
  public let types: [String]
  public let rootGiB: Int
  public let dataGiB: Int
  public let fingerprint: String
  public let spotHourlyUSD: Double
  /// SHA-256 of the verified release manifest bound to this quote.
  public let releaseDigest: String
}

/// Track an accepted launch by ID without resubmitting it.
public struct HSRACSFleetOperation: Codable, Equatable, Sendable {
  public let id: String
  public let kind: String
  public let target: String
  public let state: String
  public let steps: [String]
  public let error: String?
  public let started: String
  public let finished: String?
}

extension HSRACS {
  /// Publish only the target controller's boot files through a healthy peer.
  /// Returns the manifest key. Does not restart or replace any machine.
  public static func publishPeerBoot(_ target: String, release: String, via peer: String,
                                     on machine: String? = nil) throws -> String {
    try call("fleet.publishPeerBoot", HSRACSRequest(region: peer, id: target, version: release), on: machine)
  }

  /// Ask the home control plane to price one role in the target region.
  public static func planRegionLaunch(_ target: String, role: HSRACSLaunchRole, release: String,
                                      home: String? = nil, on machine: String? = nil) throws -> HSRACSRegionLaunch {
    try call("fleet.planRegionLaunch", HSRACSRequest(region: home, id: target, version: release, launchRole: role), on: machine)
  }

  /// Promote a reviewed plan only after explicit approval of the paid launch.
  public static func launchRegion(_ plan: HSRACSRegionLaunch, promote: Bool,
                                  home: String? = nil, on machine: String? = nil) throws -> HSRACSFleetOperation {
    try call("fleet.launchRegion", HSRACSRequest(region: home, launchPlan: plan, promote: promote), on: machine)
  }

  /// Get progress from the same home region, including any terminal error.
  public static func fleetOperation(_ id: String, home: String? = nil,
                                    on machine: String? = nil) throws -> HSRACSFleetOperation {
    try call("fleet.operation", HSRACSRequest(region: home, id: id), on: machine)
  }
}
