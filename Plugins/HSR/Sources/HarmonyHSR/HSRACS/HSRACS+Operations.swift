extension HSRACS {
  /// Regional service, certificate and maintenance health.
  public static func health(region: String? = nil, on machine: String? = nil) throws -> HSRACSHealth {
    try call("health", HSRACSRequest(region: region), on: machine)
  }

  /// The ID of a transfer currently held in a region, absent during ordinary maintenance.
  public static func currentTransfer(region: String? = nil, on machine: String? = nil) throws -> String? {
    try call("fleet.transfer", HSRACSRequest(region: region), on: machine)
  }

  /// Create and verify a regional records checkpoint. Requires a direct ACS owner's
  /// work session and the exact transfer ID. The verified checkpoint name is returned.
  public static func transferCheckpoint(for transfer: String, region: String? = nil, on machine: String? = nil) throws -> String {
    try call("fleet.checkpoint", HSRACSRequest(region: region, id: transfer), on: machine)
  }

  /// Desired component releases, including any explicit machine selection.
  public static func rollouts(region: String? = nil, on machine: String? = nil) throws -> [HSRACSRollout] {
    try call("rollouts", HSRACSRequest(region: region), on: machine)
  }

  /// Optional components and the region for a boot release.
  public struct BootOptions: HSRRequest, Equatable {
    /// Controller release, paired with the account service.
    public var controlPlane: String?
    /// Account service release, paired with the controller.
    public var account: String?
    /// Host agent and initializer release.
    public var worker: String?
    /// The region whose release store supplies the components.
    public var region: String?

    public init() {}
  }

  /// Assembles a verified boot release. Pass the installed worker base and instance alone
  /// to refresh a worker's loader. Add worker to select a new host agent and initializer.
  /// Supply controlPlane and account for a controller.
  /// Returns the new release ID without publishing a boot manifest or restarting machines.
  public static func composeBootRelease(
    base: String, instance: String, options: BootOptions = BootOptions(), on machine: String? = nil
  ) throws -> String {
    try call("fleet.releases.compose", HSRACSRequest(region: options.region, bootSources: HSRACSBootSources(
      base: base, controlPlane: options.controlPlane, account: options.account, instance: instance,
      worker: options.worker)), on: machine)
  }

  /// The latest progress of a single machine for a component.
  public static func rolloutReport(
    component: String, machine: String, region: String? = nil, on host: String? = nil
  ) throws -> HSRACSReport {
    try call("rollouts.report", HSRACSRequest(region: region, id: machine, name: component), on: host)
  }

  /// Verifies the active controller, disk and address before updating its regional plan.
  /// Returns false when all three already match.
  public static func reconcilePlacement(
    instance: String, volume: String, address: String, region: String? = nil, on host: String? = nil
  ) throws -> Bool {
    try call("fleet.reconcile", HSRACSRequest(region: region, id: instance, volume: volume, address: address), on: host)
  }

  /// Sets a component release for an explicit, nonempty machine list.
  /// Use `promote` for an explicitly approved production deployment.
  public static func deploy(
    release: String, component: String, machines: [String], region: String? = nil, on host: String? = nil
  ) throws -> HSRACSRollout {
    try call("rollouts.deploy", HSRACSRequest(
      region: region, name: component, version: release, machines: machines), on: host)
  }

  /// Approves this exact release, component and machine selection for production.
  public static func promote(
    release: String, component: String, machines: [String], region: String? = nil, on host: String? = nil
  ) throws -> HSRACSRollout {
    try call("rollouts.promote", HSRACSRequest(
      region: region, name: component, version: release, machines: machines, promote: true), on: host)
  }

  /// The options of `logPage`, set in any order:
  /// `HSRACS.LogPage().after(page.next).filter("error")`.
  public struct LogPage: HSRRequest, Equatable {
    /// The previous page's `next` cursor, to read on from it.
    public var after: Int?
    /// At most this many events.
    public var limit: Int = 20
    /// Only the events containing this, ignoring case.
    public var filter: String?
    /// The region; the computer's default control plane when nil.
    public var region: String?

    public init() {}
  }

  /// Reads a bounded page of group/stream events. Pass the previous page's
  /// `next` cursor as `after` to continue without repeating events:
  /// `logPage("instances/id", HSRACS.LogPage().after(cursor))`.
  public static func logPage(
    _ stream: String, _ page: LogPage = LogPage(), on machine: String? = nil
  ) throws -> HSRACSLogPage {
    try call(
      "logs.page",
      HSRACSRequest(region: page.region, limit: page.limit, stream: stream, filter: page.filter, after: page.after),
      on: machine)
  }
}
