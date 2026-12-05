// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRKCode` module's
// interface from it. `KCodeHSR` decodes the fields of its requests.

/// Typed `kcode` operations, answered by the KCode App (`kcode`). Each takes
/// an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another
/// machine). The machine needs `kcode` and `abs` on PATH.
///
/// A build, run or test takes its options as one request, set in any order:
/// `HSRKCode.Build().product("x").sdk("kios")`.
public enum HSRKCode {
  public enum Configuration: String, Codable, Sendable { case debug, release }

  /// What ABS may send alongside a pinned Cairn revision. Graph scope can
  /// include local dependencies elsewhere in the same Cairn workspace,
  /// even when the Work folder covers only one subdirectory.
  public enum Edits: String, Codable, Sendable { case none, package, graph }

  /// The target platform selected from the private cloud SDK catalog.
  public enum RuntimePlatform: String, Codable, Sendable { case ios, macos }

  /// The command accepted by the submitting computer's KCode daemon.
  public enum Operation: String, Codable, Sendable { case build, test, run, workflow }

  /// A job may stay in cancelling while KCode stops its workers.
  public enum State: String, Codable, Sendable {
    case queued, running, cancelling, succeeded, failed, cancelled, interrupted
  }

  /// One background job on the submitting computer. Times are Unix seconds.
  public struct Job: Codable, Sendable, Equatable {
    /// KCode's lowercase UUID, used for status, logs and cancellation.
    public var id: String
    /// What KCode is doing in this Work folder.
    public var operation: Operation
    /// True for jobs submitted through ABS.
    public var remote: Bool
    /// Most recently recorded state.
    public var state: State
    /// Time KCode accepted the job.
    public var submitted: Double
    /// Time work began, if it has started.
    public var started: Double?
    /// Time work ended, if KCode has a final result.
    public var finished: Double?
    /// Process exit status, when available.
    public var exitCode: Int?
    /// Latest compiler fraction, when reported.
    public var progress: String?
    /// Total output bytes received by KCode.
    public var bytes: Int
    /// Product, target or package name.
    public var label: String
  }

  /// Pair one MeshScale peer with the public identity verified on that peer.
  public struct TrustPeer: HSRRequest {
    /// Fully qualified MeshScale name, ending in .mesh.
    public var peer: String = ""
    /// The peer's public key from absIdentity(). Never supply private material.
    public var publicKey: String = ""
    /// Set only after the person verifies the peer and approves pairing.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Replace the submitting computer's pool of trusted outposts.
  public struct ConnectOutposts: HSRRequest {
    /// One to 31 distinct MeshScale names in scheduling order.
    public var outposts: [String] = []
    /// Set only after the person approves the complete replacement pool.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Install or update this Linux computer's persistent ABS service.
  public struct InstallOutpost: HSRRequest {
    /// The one trusted client allowed to submit work to this service.
    public var client: String = ""
    /// Allow edited source, sync, tests and uploaded SDKs. Off for a clean-only service.
    public var allowEdits: Bool = false
    /// Set only after the person approves the service, client and edit policy.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Sync a clean outpost workspace to the submitting Work folder's Cairn revision.
  public struct SyncOutpost: HSRRequest {
    /// A paired MeshScale outpost name.
    public var outpost: String = ""
    /// Set only after the person approves changing the outpost's revision.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Publish a private immutable SDK and install it on a paired outpost.
  public struct UploadRuntime: HSRRequest {
    /// An unpacked .artifactbundle directory within Work.
    public var bundle: String = ""
    /// The Swift SDK identifier declared by the bundle.
    public var sdkID: String = ""
    /// A paired MeshScale outpost name.
    public var outpost: String = ""
    /// Set only after the person approves both the private upload and installation.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Import an archive or unpacked bundle into the private library without installing it.
  public struct ImportRuntime: HSRRequest {
    /// An .absruntime file or .artifactbundle folder within Work.
    public var source: String = ""
    /// Choose a declared SDK when an unpacked bundle contains more than one.
    public var sdkID: String?
    /// Set only after the person approves this SDK and the destination account.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Save a private immutable SDK in a dedicated owner-only Work folder.
  public struct DownloadRuntime: HSRRequest {
    /// The exact ABS digest from cloudRuntimes(). It also names the archive.
    public var digest: String = ""
    /// Set only after the person approves exporting this archive into this Work folder.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Install a pinned private SDK from the current account on a paired outpost.
  public struct RestoreRuntime: HSRRequest {
    /// The exact ABS digest from cloudRuntimes().
    public var digest: String = ""
    /// A paired MeshScale outpost name.
    public var outpost: String = ""
    /// Set only after the person approves this SDK and destination.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Build a separate KwiftData and KloudKit runtime from the Work repository.
  public struct PrepareDeviceData: HSRRequest {
    /// The paired computer holding the base arm64 iPhoneOS SDK.
    public var outpost: String = ""
    /// Exact digest of the installed base SDK.
    public var digest: String = ""
    /// SwiftPM compiler jobs on the outpost, from one to four.
    public var jobs: Int = 2
    /// Include local edits to the data frameworks and their dependencies.
    public var includeGraphEdits: Bool = false
    /// Set only after the person approves the build and its edit scope.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Run a trusted project workflow on ABS in the foreground.
  public struct ABSWorkflow: HSRRequest {
    /// A workflow declared in this Work folder.
    public var name: String = ""
    /// Literal arguments for the script, after the command terminator.
    public var arguments: [String] = []
    /// A paired MeshScale outpost, or the submitting computer's pool when omitted.
    public var outpost: String?
    /// Permit edited workflow and dependency sources, potentially outside Work.
    public var includeGraphEdits: Bool = false

    public init() {}
  }

  /// Create an editable Swift workflow package under Workflows in the current project.
  public struct CreateWorkflow: HSRRequest {
    /// An unused project workflow name. Paths and shell syntax are invalid.
    public var name: String = ""
    /// Set only after the person agrees to create this package in Work.
    public var confirmed: Bool = false

    public init() {}
  }

  /// Submit a trusted, named workflow in Work to ABS with no script arguments.
  public struct StartWorkflow: HSRRequest {
    /// A name from workflows() in this Work folder.
    public var name: String = ""
    /// Set only after the person approves running this project's workflow on ABS.
    public var confirmed: Bool = false

    public init() {}
  }

  /// A build on a trusted MeshScale outpost, without KiOS aliases.
  public struct ABSBuild: HSRRequest, Equatable {
    /// Path relative to the Work folder.
    public var package: String = "."
    /// A single outpost's .mesh name. Omit to use the configured pool.
    public var outpost: String?
    /// Products to distribute across the pool. Leave empty for a target or the full package.
    public var products: [String] = []
    /// A single target, mutually exclusive with products.
    public var target: String?
    /// Use a compatible private SDK for this target. Leave all three selectors empty for the host.
    public var platform: RuntimePlatform?
    /// Use an installed Swift SDK by identifier instead of selecting a platform or a digest.
    public var swiftSDK: String?
    /// Use an uploaded SDK by digest instead of selecting a platform or an installed SDK.
    public var runtime: String?
    /// The SwiftPM configuration for all selected products.
    public var configuration: Configuration = .debug
    /// Compiler parallelism on each outpost.
    public var jobs: Int?
    /// Explicitly allow edits to the selected package or its local dependency graph.
    public var edits: Edits = .none
    /// Validate and list the build inputs without submitting a job.
    public var dryRun: Bool = false

    public init() {}
  }

  /// Focused native tests on a trusted MeshScale outpost.
  public struct ABSTest: HSRRequest, Equatable {
    /// Path relative to the Work folder.
    public var package: String = "."
    /// The required outpost's .mesh name.
    public var outpost: String = ""
    /// Required suite, test or Suite/method names separated by a vertical bar.
    public var filter: String = ""
    /// Compiler parallelism on the selected outpost.
    public var jobs: Int?
    /// Explicitly allow edits to the selected package or its local dependency graph.
    public var edits: Edits = .none

    public init() {}
  }

  /// The options of `build`.
  public struct Build: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// One product to build; every target when nil.
    public var product: String?
    /// One target to build; every target when nil.
    public var target: String?
    public var configuration: Configuration = .debug
    /// Where it is to run, such as `platform=iOS Simulator,name=iPhone 17`;
    /// this computer when nil.
    public var destination: String?
    /// A name `sdkList()` lists, or a `.sdk` path.
    public var sdk: String?

    public init() {}
  }

  /// The options of `run`.
  public struct Run: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// The product to run; the package's only one when nil.
    public var product: String?
    /// The target to run when selecting an executable by target.
    public var target: String?
    /// The arguments the program gets.
    public var arguments: [String] = []
    public var configuration: Configuration = .debug
    /// Where to run it, as for `Build`.
    public var destination: String?
    /// An SDK, as for `Build`.
    public var sdk: String?

    public init() {}
  }

  /// The options of `test`.
  public struct Test: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// One test product; all of them when nil.
    public var product: String?
    /// One test target; all of them when nil.
    public var target: String?
    /// Only the tests matching this regular expression.
    public var filter: String?
    public var configuration: Configuration = .debug
    /// Where to run them, as for `Build`.
    public var destination: String?
    /// An SDK, as for `Build`.
    public var sdk: String?

    public init() {}
  }

  /// The options of `kiosBuild`.
  public struct KiOSBuild: HSRRequest, Equatable {
    /// The KiOS sources, relative to the Work folder; kcode's default when nil.
    public var tree: String?
    /// Where the SDK is written, relative to the Work folder; kcode's default
    /// when nil.
    public var out: String?
    public var configuration: Configuration = .debug

    public init() {}
  }

  /// Builds the package, or one product or target:
  /// `build(HSRKCode.Build().product("x").configuration(.release))`. The
  /// output holds the compiler's errors when it fails.
  public static func build(_ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("build", request, on: machine)
  }

  /// Return this computer's ABS public identity, creating the key pair if needed.
  public static func absIdentity(on machine: String? = nil) throws -> HSRCommandResult {
    try call("absIdentity", "", on: machine)
  }

  /// Pin the verified public identity of a trusted MeshScale peer.
  public static func trustPeer(_ request: TrustPeer, on machine: String? = nil) throws -> HSRCommandResult {
    try call("trustPeer", request, on: machine)
  }

  /// Register this Work folder as the outpost workspace after the person agrees.
  public static func registerOutpost(confirmed: Bool, on machine: String? = nil) throws -> HSRCommandResult {
    try call("registerOutpost", confirmed, on: machine)
  }

  /// Install or update the Linux service for one approved client.
  public static func installOutpost(_ request: InstallOutpost, on machine: String? = nil) throws -> HSRCommandResult {
    try call("installOutpost", request, on: machine)
  }

  /// Verify and select a pool of paired MeshScale outposts.
  public static func connectOutposts(_ request: ConnectOutposts, on machine: String? = nil) throws -> HSRCommandResult {
    try call("connectOutposts", request, on: machine)
  }

  /// Check whether the submitting computer's saved outposts are ready.
  public static func outpostStatus(on machine: String? = nil) throws -> HSRCommandResult {
    try call("outpostStatus", "", on: machine)
  }

  /// Update the outpost's clean workspace to this Work folder's Cairn revision.
  public static func syncOutpost(_ request: SyncOutpost, on machine: String? = nil) throws -> HSRCommandResult {
    try call("syncOutpost", request, on: machine)
  }

  /// List the SDK identifiers and digests present on a paired outpost.
  public static func runtimes(onOutpost outpost: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("runtimes", outpost, on: machine)
  }

  /// List immutable SDKs in the signed-in account's private ACS catalog.
  /// Pass the previous page's next cursor to read older releases.
  public static func cloudRuntimes(before cursor: String = "", on machine: String? = nil) throws -> HSRCommandResult {
    try call("cloudRuntimes", cursor, on: machine)
  }

  /// Look up the latest private SDK for a platform without downloading it.
  public static func latestRuntime(for platform: RuntimePlatform, on machine: String? = nil) throws -> HSRCommandResult {
    try call("latestRuntime", platform, on: machine)
  }

  /// Read one private SDK's identifier, size, archive hash and targets by ABS digest.
  public static func cloudRuntime(_ digest: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("cloudRuntime", digest, on: machine)
  }

  /// Publish one SDK directory from Work privately to ACS and install it on a paired outpost.
  public static func uploadRuntime(_ request: UploadRuntime, on machine: String? = nil) throws -> HSRCommandResult {
    try call("uploadRuntime", request, on: machine)
  }

  /// Verify a local SDK and store it privately without contacting an outpost.
  public static func importRuntime(_ request: ImportRuntime, on machine: String? = nil) throws -> HSRCommandResult {
    try call("importRuntime", request, on: machine)
  }

  /// Export a new private <digest>.absruntime file in Work, outside shared and source folders.
  public static func downloadRuntime(_ request: DownloadRuntime, on machine: String? = nil) throws -> HSRCommandResult {
    try call("downloadRuntime", request, on: machine)
  }

  /// Install an exact SDK from the private catalog on another paired outpost.
  public static func restoreRuntime(_ request: RestoreRuntime, on machine: String? = nil) throws -> HSRCommandResult {
    try call("restoreRuntime", request, on: machine)
  }

  /// Build a separate device SDK on the selected outpost. Returns its digest and SDK identifier.
  public static func prepareDeviceData(_ request: PrepareDeviceData, on machine: String? = nil) throws -> HSRCommandResult {
    try call("prepareDeviceData", request, on: machine)
  }

  /// Discover workflow names without compiling them or sharing their paths.
  public static func workflows(on machine: String? = nil) throws -> [String] {
    try call("workflows", "", on: machine)
  }

  /// Create a new project workflow from KCode's template without running it.
  public static func createWorkflow(_ request: CreateWorkflow, on machine: String? = nil) throws -> HSRCommandResult {
    try call("createWorkflow", request, on: machine)
  }

  /// Run a trusted workflow through ABS. Only include graph edits with the person's approval.
  public static func absWorkflow(_ request: ABSWorkflow, on machine: String? = nil) throws -> HSRCommandResult {
    try call("absWorkflow", request, on: machine)
  }

  /// Start an approved workflow on ABS and return its Work-bound job ID.
  public static func startWorkflow(_ request: StartWorkflow, on machine: String? = nil) throws -> String {
    try call("startWorkflow", request, on: machine)
  }

  /// Build on ABS with aliases supplied only by the chosen SDK. Use `.dryRun(true)` to check the plan first.
  /// Edits require explicit `.edits(.package)` or `.edits(.graph)`. Graph scope
  /// includes local dependencies elsewhere in the same Cairn workspace.
  public static func absBuild(_ request: ABSBuild, on machine: String? = nil) throws -> HSRCommandResult {
    try call("absBuild", request, on: machine)
  }

  /// Test a named suite or method through ABS. Set `.outpost("worker.mesh")` and `.filter("Suite")`.
  /// Edits require explicit `.edits(.package)` or `.edits(.graph)`. Graph scope
  /// includes local dependencies elsewhere in the same Cairn workspace.
  public static func absTest(_ request: ABSTest, on machine: String? = nil) throws -> HSRCommandResult {
    try call("absTest", request, on: machine)
  }

  /// Builds and runs a product with arguments:
  /// `run(HSRKCode.Run().product("tool").arguments(["--help"]))`.
  public static func run(_ request: Run = Run(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("run", request, on: machine)
  }

  /// Run a Swift workflow in this Work folder with literal script arguments.
  /// Only use a trusted project. The script runs with this computer's permissions.
  public static func workflow(_ name: String, arguments: [String] = [], on machine: String? = nil) throws -> HSRCommandResult {
    try call("workflow", [name] + arguments, on: machine)
  }

  /// Runs the package's tests, only those matching the request's `filter`
  /// when given: `test(HSRKCode.Test().filter("ParserTests"))`.
  public static func test(_ request: Test = Test(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("test", request, on: machine)
  }

  /// Builds the KiOS SDK (`kcode kios build`).
  public static func kiosBuild(_ request: KiOSBuild = KiOSBuild(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("kiosBuild", request, on: machine)
  }

  /// The installed SDKs, as JSON (`kcode sdk list --json`).
  public static func sdkList(on machine: String? = nil) throws -> HSRCommandResult {
    try call("sdkList", KiOSBuild(), on: machine)
  }

  /// Checks the kcode setup (`kcode doctor`).
  public static func doctor(on machine: String? = nil) throws -> HSRCommandResult {
    try call("doctor", KiOSBuild(), on: machine)
  }

  /// Submit a local build and return its job ID immediately.
  public static func startBuild(_ request: Build = Build(), on machine: String? = nil) throws -> String {
    try call("startBuild", request, on: machine)
  }

  /// Submit a local test with a filter and return its job ID immediately.
  public static func startTest(_ request: Test, on machine: String? = nil) throws -> String {
    try call("startTest", request, on: machine)
  }

  /// Submit an ABS build and return its local job ID. Use absBuild for dry runs.
  /// Graph edits can include dependencies outside Work in the same Cairn workspace.
  public static func startABSBuild(_ request: ABSBuild, on machine: String? = nil) throws -> String {
    try call("startABSBuild", request, on: machine)
  }

  /// Submit a focused ABS test and return its local job ID. Graph edits can
  /// include dependencies outside Work in the same Cairn workspace.
  public static func startABSTest(_ request: ABSTest, on machine: String? = nil) throws -> String {
    try call("startABSTest", request, on: machine)
  }

  /// List recent jobs submitted in this Work folder on this computer.
  public static func jobs(on machine: String? = nil) throws -> [Job] {
    try call("jobs", "", on: machine)
  }

  /// Read one job's state and progress in the same Work folder on the submitting computer.
  public static func status(_ id: String, on machine: String? = nil) throws -> Job {
    try call("status", id, on: machine)
  }

  /// Read a bounded snapshot of a job's logs without waiting for completion.
  public static func logs(_ id: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("logs", id, on: machine)
  }

  /// Request cancellation of a job. Check its status for the final outcome.
  public static func cancel(_ id: String, on machine: String? = nil) throws -> HSRCommandResult {
    try call("cancel", id, on: machine)
  }

  private static func call<Request: Encodable, Answer: Decodable>(
    _ operation: String, _ request: Request, on machine: String?
  ) throws -> Answer {
    try HSRRemoteCall.call(plugin: "kcode", operation: operation, request: request, on: machine, as: Answer.self)
  }
}
