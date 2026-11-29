// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRMeshScale` module's
// interface from it, and the App's plugin shares its types.

/// The arguments of a MeshScale call, shared by the script API and the
/// App's HSR plugin. Credentials ride here, never in process arguments:
/// the plugin hands them to `meshscale` through its environment
/// (`MESH_SETUP_KEY`, `MESH_ADMIN_TOKEN`, …), so they do not appear in
/// the host's process list.
public struct HSRMeshScaleRequest: Codable, Sendable {
  /// The device name for `enroll`, the key label for `setupKey`.
  public var name: String?
  /// A mesh enrollment key (`ms_…`), for `enroll`.
  public var setupKey: String?
  /// A TCS bearer token, for `enroll` or as the `federate` permission proof.
  public var tcsToken: String?
  /// The control plane's admin token, for `setupKey`, `federate` and
  /// `federations`.
  public var adminToken: String?
  /// The management URL; the control plane's default applies when nil.
  public var management: String?
  /// The remote control plane's endpoint, for `federate`.
  public var endpoint: String?
  /// The pre-shared federation secret, for `federate` without TCS.
  public var secret: String?
  /// Re-enroll even though the device already belongs to a control plane.
  public var force: Bool
  /// Which page of a long answer, from 1.
  public var page: Int?

  public init(
    name: String? = nil, setupKey: String? = nil, tcsToken: String? = nil,
    adminToken: String? = nil, management: String? = nil, endpoint: String? = nil,
    secret: String? = nil, force: Bool = false, page: Int? = nil
  ) {
    self.name = name
    self.setupKey = setupKey
    self.tcsToken = tcsToken
    self.adminToken = adminToken
    self.management = management
    self.endpoint = endpoint
    self.secret = secret
    self.force = force
    self.page = page
  }
}

/// Typed MeshScale operations: this machine's mesh daemon and its control
/// plane. Each takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md,
/// Calls on another machine), so a script can bring the mesh up on the Mac
/// and read the peers of the box in one reply.
public enum HSRMeshScale {
  /// This machine's mesh state — enrollment, up/down, mesh address and
  /// DNS zone — followed by its peer table, 40 lines a page.
  public static func status(page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("status", HSRMeshScaleRequest(page: page), on: machine)
  }

  /// The machine's live peer sessions: each peer's name, endpoint (or the
  /// relay it rides) and bytes moved, 40 lines a page.
  public static func peers(page: Int = 1, on machine: String? = nil) throws -> HSRCommandResult {
    try call("peers", HSRMeshScaleRequest(page: page), on: machine)
  }

  /// Brings the mesh interface up: WireGuard sessions start and Magic DNS
  /// names resolve.
  public static func up(on machine: String? = nil) throws -> HSRCommandResult {
    try call("up", HSRMeshScaleRequest(), on: machine)
  }

  /// Tears the mesh interface down; the enrollment is kept.
  public static func down(on machine: String? = nil) throws -> HSRCommandResult {
    try call("down", HSRMeshScaleRequest(), on: machine)
  }

  /// The options of `enroll`, set in any order:
  /// `HSRMeshScale.Enroll().setupKey(key).name("build-box")`.
  public struct Enroll: HSRRequest, Equatable {
    /// A mesh enrollment key (`ms_…`) minted by `setupKey`.
    public var setupKey: String?
    /// A TCS bearer token, instead of a setup key.
    public var tcsToken: String?
    /// The device name; the machine's own when nil.
    public var name: String?
    /// Re-enroll even though the device already belongs to a control plane.
    public var force: Bool = false

    public init() {}
  }

  /// The options of `federate`, set in any order:
  /// `HSRMeshScale.Federate().secret(shared).management(url)`.
  public struct Federate: HSRRequest, Equatable {
    /// The permission proof TCS evaluates (`meshscale:Federate`).
    public var tcsToken: String?
    /// The pre-shared secret, for meshes not gated by TCS.
    public var secret: String?
    /// The local control plane's management URL; its default when nil.
    public var management: String?

    public init() {}
  }

  /// Enrolls this machine in a mesh, with a setup key minted by `setupKey`
  /// or with a TCS bearer token: `enroll(HSRMeshScale.Enroll().setupKey(key))`.
  /// A device belongs to exactly one control plane: enroll fails while one
  /// is set unless the request's `force` replaces it.
  public static func enroll(_ request: Enroll = Enroll(), on machine: String? = nil) throws -> HSRCommandResult {
    try call(
      "enroll",
      HSRMeshScaleRequest(name: request.name, setupKey: request.setupKey, tcsToken: request.tcsToken, force: request.force),
      on: machine)
  }

  /// Mints an enrollment key on a control plane and answers it; enroll
  /// other devices with the key as `setupKey`. Needs the control plane's
  /// admin token.
  public static func setupKey(
    label: String = "agent", management: String? = nil, adminToken: String,
    on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call(
      "setup-key",
      HSRMeshScaleRequest(name: label, adminToken: adminToken, management: management),
      on: machine)
  }

  /// Links this control plane to the mesh at `endpoint`: every peer of each
  /// mesh becomes visible to the other's clients in one merged map. Needs
  /// the local control plane's admin token, and the request's `tcsToken` or
  /// `secret`: `federate(endpoint: url, adminToken: token, HSRMeshScale.Federate().secret(shared))`.
  public static func federate(
    endpoint: String, adminToken: String, _ request: Federate = Federate(), on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call(
      "federation.request",
      HSRMeshScaleRequest(
        tcsToken: request.tcsToken, adminToken: adminToken, management: request.management, endpoint: endpoint,
        secret: request.secret),
      on: machine)
  }

  /// The control plane's federation links: each linked mesh with its
  /// peer count and last sync, 40 lines a page. Needs the admin token.
  public static func federations(
    management: String? = nil, adminToken: String, page: Int = 1, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call(
      "federation.list",
      HSRMeshScaleRequest(adminToken: adminToken, management: management, page: page),
      on: machine)
  }

  private static func call(
    _ operation: String, _ request: HSRMeshScaleRequest, on machine: String?
  ) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "meshscale", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}
