// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
#if canImport(WASILibc)
  import WASILibc
#endif

/// What an error says: its `errorDescription` when it has one, else the error
/// itself. `localizedDescription` is full Foundation's, which scripts do not
/// link.
func describe(_ error: any Error) -> String {
  #if !os(WASI)
    // Foundation's own words, such as "The file doesn’t exist.", not its dump.
    if let error = error as? CocoaError { return error.localizedDescription }
  #endif
  return (error as? any LocalizedError)?.errorDescription ?? "\(error)"
}

/// Typed response from SwiftPM, Cargo or Cairn.
public struct HSRCommandResult: Codable, Sendable, Equatable {
  public var exitCode: Int32
  public var output: String
  public var succeeded: Bool { exitCode == 0 }

  public init(exitCode: Int32, output: String) {
    self.exitCode = exitCode
    self.output = output
  }
}

/// In a sentence or a row it reads as what the command wrote, and how it ended
/// when it failed.
extension HSRCommandResult: CustomStringConvertible {
  public var description: String {
    let written = String(output.reversed().drop(while: \.isWhitespace).reversed())
    guard !succeeded else { return written }
    return written.isEmpty ? "exit code \(exitCode)" : "\(written)\nexit code \(exitCode)"
  }
}

/// A capability call carried over HSR's versioned host ABI, in ``HSRWire``'s encoding.
struct HSRHostRequest: Codable, Sendable {
  var plugin: String
  var component: HSRPluginComponent
  var operation: String
  var payload: Data
  var appID: String?
  /// The machine the call runs on; nil where the script runs
  /// (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  var on: String?

  init(
    plugin: String, component: HSRPluginComponent = .plugin, operation: String, payload: Data, appID: String? = nil,
    on: String? = nil
  ) {
    self.plugin = plugin
    self.component = component
    self.operation = operation
    self.payload = payload
    self.appID = appID
    self.on = on
  }
}

enum HSRPluginContext {
  nonisolated(unsafe) static var appID: String?
}

public enum HSRPluginComponent: String, Codable, Sendable {
  case plugin
  case helper
}

/// A capability result carried over HSR's host ABI.
public struct HSRHostResponse: Codable, Sendable {
  public var payload: Data?
  public var error: String?
  /// Set when the real answer was too big for the buffer the module
  /// offered: its size in bytes. The host keeps it, and the module collects
  /// it by calling again with ``collectPendingRequest`` and a buffer that
  /// size.
  public var pending: Int?

  public init(payload: Data?, error: String?, pending: Int? = nil) {
    self.payload = payload
    self.error = error
    self.pending = pending
  }

  /// The request bytes that collect the answer the host kept for this
  /// module (``pending``). It is not a Kten document, so no real request matches it.
  public static let collectPendingRequest = Data("hsr:collect-pending-answer".utf8)

  static func success(_ value: some Encodable) throws -> Self {
    Self(payload: try HSRWire.encode(value), error: nil)
  }

  static func failure(_ error: some Error) -> Self {
    Self(payload: nil, error: describe(error))
  }

  /// The encoded failure response for `error`, for ABI entry points that
  /// must answer with bytes and cannot throw.
  ///
  /// Encoding two optional strings only fails when the encoder itself is
  /// broken; the answer is then a hand-written failure
  /// (``HSRWire/failureDocument(_:)``) that says so, with the encoder's own
  /// error, so the host still sees what went wrong.
  static func encodedFailure(_ error: some Error) -> Data {
    do {
      return try HSRWire.encode(failure(error))
    } catch let encodingError {
      return HSRWire.failureDocument(
        "The failure could not be encoded (\(describe(encodingError))); it was: \(describe(error))")
    }
  }
}

/// Lets an HSR script call one installed App's typed plugin API.
public struct HSRApp: Sendable {
  public let id: String

  public init(id: String) { self.id = id }

  /// Calls an operation exported by this App's HSR plugin.
  public func call<Request: Encodable, Response: Decodable>(
    _ operation: String, request: Request, as response: Response.Type = Response.self, on machine: String?
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: id, operation: operation, request: request, on: machine, as: response)
  }

  public func call<Request: Encodable, Response: Decodable>(
    _ operation: String, request: Request, as response: Response.Type
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: id, operation: operation, request: request, as: response)
  }

  /// Calls the reusable Helper shipped by this App, sharing the same API the
  /// App's UI uses while its Helper is already loaded.
  public func callHelper<Request: Encodable, Response: Decodable>(
    _ operation: String, request: Request, as response: Response.Type
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: id, component: .helper, operation: operation, request: request, as: response)
  }
}

/// One executable an installed App declares in `HostTools`, on one computer.
public struct HSRHostTool: Codable, Sendable, Equatable {
  /// The App's id, such as `meshscale`.
  public var app: String
  public var appName: String
  /// The executable's name, such as `meshscale`.
  public var tool: String
  /// Where the computer's login `PATH` finds it; nil when it is missing.
  public var path: String?
  public var isAvailable: Bool { path != nil }

  public init(app: String, appName: String, tool: String, path: String?) {
    self.app = app
    self.appName = appName
    self.tool = tool
    self.path = path
  }
}

extension HSR {
  /// The executables the computer's installed Apps (only `app`'s when given)
  /// need on the host, each with where it was found or nil when missing: an
  /// App whose tool is missing fails its calls there until it is installed.
  public static func hostTools(app: String? = nil, on machine: String? = nil) throws -> [HSRHostTool] {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "hostTools", request: [app].compactMap { $0 }, on: machine,
      as: [HSRHostTool].self)
  }

  /// Selects an installed App plugin by its stable manifest id.
  public static func app(_ id: String) -> HSRApp { HSRApp(id: id) }

  /// The durable KwiftDB namespace belonging to the current App plugin.
  public static var appData: HSRAppDataStore { HSRAppDataStore(appID: HSRPluginContext.appID) }

  /// Shared pages available to installed App plugins.
  public static var pages: HSRPageStore { HSRPageStore() }
}

/// One of Harmony's pages without its blocks (docs/PAGES.md): what
/// `HSR.pages.list()` answers. A page's content is read and written as XML.
public struct HSRPage: Codable, Sendable, Equatable, Identifiable {
  public var id: String
  public var parent: String?
  public var title: String
  public var icon: String?
  public var section: String?
  public var order: Double
  public var project: String?
  /// 1 when created, one more on every change; nil for a page not saved yet.
  public var version: Int64?
  public var created: Int64
  public var updated: Int64

  public init(
    id: String, parent: String? = nil, title: String, icon: String? = nil,
    section: String? = nil, order: Double = 0,
    project: String? = nil, version: Int64? = nil, created: Int64, updated: Int64
  ) {
    self.id = id
    self.parent = parent
    self.title = title
    self.icon = icon
    self.section = section
    self.version = version
    self.order = order
    self.project = project
    self.created = created
    self.updated = updated
  }
}

public struct HSRPageStore: Sendable {
  public init() {}

  /// Every page of the person's pages, without blocks.
  public func list() throws -> [HSRPage] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "pages.list", request: HSRNoArguments(), as: [HSRPage].self)
  }

  /// Creates a page without blocks, or changes an existing page's fields
  /// (title, icon, parent, order, section, project) and keeps its blocks.
  public func save(_ page: HSRPage) throws {
    _ = try HSRRemoteCall.call(plugin: "HSR", operation: "pages.save", request: page, as: Bool.self)
  }

  /// Deletes the page with this id.
  public func delete(id: String) throws {
    _ = try HSRRemoteCall.call(plugin: "HSR", operation: "pages.delete", request: HSRPageID(id: id), as: Bool.self)
  }
}

struct HSRNoArguments: Codable, Sendable {}
public struct HSRPageID: Codable, Sendable {
  public var id: String
  public init(id: String) { self.id = id }
}

/// Typed access to the current App's durable data in KwiftDB.
public struct HSRAppDataStore: Sendable {
  private let appID: String?

  init(appID: String?) { self.appID = appID }

  /// The current App's value saved under `key`, decoded from its Kten
  /// bytes (docs/DATA.md, App data), or nil.
  public func read<Value: Decodable>(forKey key: String, as type: Value.Type = Value.self) throws -> Value? {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    let value: Data? = try HSRRemoteCall.call(
      plugin: "HSR", operation: "appData.read", request: HSRAppDataReadRequest(key: key),
      appID: appID, as: Data?.self)
    guard let value else { return nil }
    return try HSRWire.decode(Value.self, from: value)
  }

  /// Saves a value for the current App under `key`, durably, as Kten
  /// bytes (docs/DATA.md, App data), as the App's UI reads them.
  public func save<Value: Encodable>(_ value: Value, forKey key: String) throws {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "appData.save",
      request: HSRAppDataSaveRequest(key: key, value: try HSRWire.encode(value), updated: Self.now()),
      appID: appID, as: Bool.self)
  }

  /// The current App's bytes under `key` as stored, or nil, for an App
  /// that encodes its values itself.
  public func readBytes(forKey key: String) throws -> Data? {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    return try HSRRemoteCall.call(
      plugin: "HSR", operation: "appData.read", request: HSRAppDataReadRequest(key: key),
      appID: appID, as: Data?.self)
  }

  /// Saves `bytes` for the current App under `key`, as they are.
  public func saveBytes(_ bytes: Data, forKey key: String) throws {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "appData.save",
      request: HSRAppDataSaveRequest(key: key, value: bytes, updated: Self.now()),
      appID: appID, as: Bool.self)
  }

  /// Deletes the current App's value under `key`.
  public func delete(forKey key: String) throws {
    guard let appID else { throw HSRPluginCallError.appDataRequiresAppPlugin }
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "appData.delete", request: HSRAppDataReadRequest(key: key),
      appID: appID, as: Bool.self)
  }

  private static func now() -> Int64 { Int64(Date.now.timeIntervalSince1970 * 1_000) }
}

public struct HSRAppDataReadRequest: Codable, Sendable {
  public var key: String
  public init(key: String) { self.key = key }
}

public struct HSRAppDataSaveRequest: Codable, Sendable {
  public var key: String
  public var value: Data
  public var updated: Int64
  public init(key: String, value: Data, updated: Int64) {
    self.key = key
    self.value = value
    self.updated = updated
  }
}

/// Request received by a prebuilt App HSR plugin.
public struct HSRAppPluginRequest: Codable, Sendable {
  public var appID: String
  public var operation: String
  public var payload: Data

  public init(appID: String, operation: String, payload: Data) {
    self.appID = appID
    self.operation = operation
    self.payload = payload
  }
}

/// The arguments of a SwiftPM, Cargo or Cairn call, shared by the plugins.
public struct HSRPackageRequest: Codable, Sendable {
  public var package: String?
  public var target: String?
  public var product: String?
  public var filter: String?
  public var triple: String?
  public var configuration: String?
  public var arguments: [String]?
  /// Which page of a long answer, from 1.
  public var page: Int?
  /// A toolchain's name, such as a rustup toolchain's.
  public var toolchain: String?

  public init(
    package: String? = nil, target: String? = nil, product: String? = nil,
    filter: String? = nil, triple: String? = nil, configuration: String? = nil,
    arguments: [String]? = nil, page: Int? = nil, toolchain: String? = nil
  ) {
    self.page = page
    self.toolchain = toolchain
    self.package = package
    self.target = target
    self.product = product
    self.filter = filter
    self.triple = triple
    self.configuration = configuration
    self.arguments = arguments
  }
}

/// One host process an App's HSR plugin asks to run (PLUGIN_ARCHITECTURE.md,
/// Host processes). The host refuses it from a script.
public struct HSRProcessRequest: Codable, Sendable {
  /// The program's name, such as `swift`, `cargo` or `cairn`; the host finds it.
  public var executable: String
  /// Its arguments, passed as they are, never through a shell.
  public var arguments: [String]
  /// The folder it runs in, relative to the Work folder; nil for the Work folder.
  public var directory: String?
  /// Variables added to its environment.
  public var environment: [String: String]?
  /// Bytes sent to standard input; the command and these bytes are never combined into a shell string.
  public var input: Data?
  /// At most this long, and never past the script's own limit.
  public var timeoutSeconds: Int64?
  /// Hand `input` over as a file instead of on standard input: the host
  /// writes it to a temporary file only the person can read, puts the file's
  /// path where an argument holds ``inputFilePlaceholder``, and removes the
  /// file when the process ends. For a tool that reads its input twice, as
  /// the AWS CLI does `--cli-input-json`, which a pipe cannot give it.
  public var inputAsFile: Bool?
  /// False for a program whose output is only data for the plugin to read:
  /// it stays out of the script's live output, which then shows what the
  /// script itself writes. Nil, as from an App built before this, shows it.
  public var showsOutput: Bool?
  /// True when the App marks this run as one that only reads: it changes
  /// nothing and answers no password, key or token. The person's Bot may use
  /// only such runs. Nil, as from an App built before this, is not marked.
  public var readOnly: Bool?

  /// What an argument holds where the input file's path goes:
  /// `file://{hsr-input-file}`.
  public static let inputFilePlaceholder = "{hsr-input-file}"

  public init(
    executable: String, arguments: [String], directory: String? = nil, environment: [String: String]? = nil,
    input: Data? = nil, timeoutSeconds: Int64? = nil, inputAsFile: Bool? = nil,
    showsOutput: Bool? = nil, readOnly: Bool? = nil
  ) {
    self.executable = executable
    self.arguments = arguments
    self.directory = directory
    self.environment = environment
    self.input = input
    self.timeoutSeconds = timeoutSeconds
    self.inputAsFile = inputAsFile
    self.showsOutput = showsOutput
    self.readOnly = readOnly
  }
}

/// Host processes, for App HSR plugins only.
public enum HSRProcess {
  /// Runs `executable` with `arguments` in `directory` and answers its exit
  /// status and output (stdout and stderr together, the end kept). `input` is
  /// written to standard input, or with `inputAsFile` to a private file whose
  /// path replaces ``HSRProcessRequest/inputFilePlaceholder`` in the
  /// arguments, and is never put in the argument list itself. Without
  /// `showsOutput` the script's live output leaves out what it prints.
  /// Pass `readOnly` when the run changes nothing and answers no password,
  /// key or token: the person's Bot may use only those.
  public static func run(
    _ executable: String, _ arguments: [String], in directory: String? = nil,
    environment: [String: String]? = nil, input: Data? = nil, timeoutSeconds: Int64? = nil, inputAsFile: Bool = false,
    showsOutput: Bool = true, readOnly: Bool = false
  ) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "process.run",
      request: HSRProcessRequest(
        executable: executable, arguments: arguments, directory: directory, environment: environment,
        input: input, timeoutSeconds: timeoutSeconds, inputAsFile: inputAsFile ? true : nil,
        showsOutput: showsOutput ? nil : false, readOnly: readOnly ? true : nil),
      as: HSRCommandResult.self)
  }
}


/// Sends one typed call to the host over HSR's ABI; the plugins' modules use
/// it too.
public enum HSRRemoteCall {
  public static func call<Request: Encodable, Response: Decodable>(
    plugin: String, component: HSRPluginComponent = .plugin, operation: String,
    request: Request, appID: String? = nil, on machine: String? = nil, as response: Response.Type
  ) throws -> Response {
    let bytes = try Self.request(
      plugin: plugin, component: component, operation: operation, payload: try HSRWire.encode(request),
      appID: appID ?? HSRPluginContext.appID, on: machine)
    return try HSRWire.decode(Response.self, from: try payload(of: try send(bytes)))
  }

  /// One HSR host request's bytes, as a host reads them.
  public static func request(
    plugin: String, component: HSRPluginComponent = .plugin, operation: String, payload: Data,
    appID: String?, on machine: String? = nil
  ) throws -> Data {
    try HSRWire.encode(HSRHostRequest(
      plugin: plugin, component: component, operation: operation, payload: payload, appID: appID, on: machine))
  }

  /// The result's bytes in an HSR answer's bytes.
  ///
  /// - Throws: ``HSRPluginCallError`` with the answer's error, or when it
  ///   has neither.
  public static func payload(of answer: Data) throws -> Data {
    let hostResponse = try HSRWire.decode(HSRHostResponse.self, from: answer)
    if let error = hostResponse.error { throw HSRPluginCallError.answeredWithError(error) }
    guard let payload = hostResponse.payload else { throw HSRPluginCallError.emptyResponse }
    return payload
  }

  private static func send(_ request: Data) throws -> Data {
    guard request.count <= maximumRequestBytes else { throw HSRPluginCallError.requestTooLarge(request.count) }
    if HSRCallRecorder.isRecording { throw try HSRCallRecorder.note(request) }
    #if os(WASI)
      // A call may take long: what the script showed before it reaches the model now.
      fflush(nil)
      var response = [UInt8](repeating: 0, count: maximumResponseBytes)
      let count = request.withUnsafeBytes { requestBuffer in
        response.withUnsafeMutableBytes { responseBuffer in
          hsrHostCall(
            requestBuffer.baseAddress!, Int32(requestBuffer.count),
            responseBuffer.baseAddress!, Int32(responseBuffer.count))
        }
      }
      guard count >= 0 else { throw HSRPluginCallError.hostCallFailed(count) }
      guard count <= response.count else { throw HSRPluginCallError.hostCallFailed(-1) }
      let answer = Data(response.prefix(Int(count)))
      // A small answer may say the real one was too big and is kept: fetch it.
      guard answer.count <= Self.pendingNoticeBytes else { return answer }
      // An answer that is not HSR's fails here as it would in `payload(of:)`.
      let notice = try HSRWire.decode(HSRHostResponse.self, from: answer)
      guard let size = notice.pending else { return answer }
      return try collectPending(size: size)
    #else
      throw HSRPluginCallError.hostOnlyInWASM
    #endif
  }

  #if os(WASI)
    /// Collects the answer the host kept because it was too big for the
    /// first buffer, into a buffer of exactly its `size`.
    private static func collectPending(size: Int) throws -> Data {
      guard size > 0, size <= maximumCollectedBytes else { throw HSRPluginCallError.hostCallFailed(-1) }
      var response = [UInt8](repeating: 0, count: size)
      let request = HSRHostResponse.collectPendingRequest
      let count = request.withUnsafeBytes { requestBuffer in
        response.withUnsafeMutableBytes { responseBuffer in
          hsrHostCall(
            requestBuffer.baseAddress!, Int32(requestBuffer.count),
            responseBuffer.baseAddress!, Int32(responseBuffer.count))
        }
      }
      guard count >= 0 else { throw HSRPluginCallError.hostCallFailed(count) }
      guard count <= response.count else { throw HSRPluginCallError.hostCallFailed(-1) }
      return Data(response.prefix(Int(count)))
    }
  #endif

  private static let maximumRequestBytes = 256 * 1024
  private static let maximumResponseBytes = 1024 * 1024
  /// The largest answer the host keeps for collecting.
  private static let maximumCollectedBytes = 64 * 1024 * 1024
  /// Answers this small are checked for a `pending` notice; real answers
  /// are seldom this small, and decoding them twice would cost little.
  private static let pendingNoticeBytes = 1024
}

#if os(WASI)
  // The C calling convention: Swift's own adds two hidden parameters on
  // WebAssembly, which the host's four-parameter `hsr.call` does not take.
  @_extern(wasm, module: "hsr", name: "call")
  @_extern(c)
  private func hsrHostCall(
    _ request: UnsafeRawPointer, _ requestCount: Int32,
    _ response: UnsafeMutableRawPointer, _ responseCapacity: Int32
  ) -> Int32
#endif

public enum HSRPluginCallError: Error, Equatable, Sendable, LocalizedError {
  case hostOnlyInWASM
  case appDataRequiresAppPlugin
  case appContextMissing
  case requestTooLarge(Int)
  case hostCallFailed(Int32)
  case emptyResponse
  /// The host, or the App the call reached, answered with this error.
  case answeredWithError(String)

  public var errorDescription: String? {
    switch self {
    case .hostOnlyInWASM: "HSR plugin calls are available only inside a Harmony Work script."
    case .appDataRequiresAppPlugin: "App data is available only from an App's HSR plugin."
    case .appContextMissing: "The App Helper call is missing its app context."
    case .requestTooLarge(let size): "The HSR request is too large (\(size) bytes)."
    case .hostCallFailed(let code): "The HSR host call failed (code \(code))."
    case .emptyResponse: "The HSR host returned an empty response."
    case .answeredWithError(let message): message
    }
  }
}
