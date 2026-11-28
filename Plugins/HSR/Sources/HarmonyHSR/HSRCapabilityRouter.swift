#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRToolList

/// Routes the guest's stable HSR ABI: the base runtime's own operations, and
/// calls to enabled Apps' HSR plugins. Only App plugins may run host
/// processes; a script gets no Process, shell or command capability.
public struct HSRCapabilityRouter: Sendable {
  public let workFolder: URL
  public let timeoutSeconds: Int64
  private let files: HSRFileSystem
  private let pluginDirectories: [URL]
  private let appData: (@Sendable (String, String, Data) throws -> Data)?
  /// Sends a request to another machine and answers its HSR answer
  /// (PLUGIN_ARCHITECTURE.md, Calls on another machine); nil where calls
  /// cannot be forwarded.
  private let relay: (@Sendable (_ machine: String, _ request: Data) throws -> Data)?
  /// This computer's machine id: a request `on` it runs here.
  private let localMachine: String?
  /// Hears the live output of the run: what the script prints and what the
  /// host processes its App plugins run print, as it comes (docs/DATA.md,
  /// Background jobs); nil when nobody follows it.
  public let liveOutput: (@Sendable (Data) -> Void)?
  public let cancellation: HSRCancellationToken

  public init(
    workFolder: URL, timeoutSeconds: Int64, pluginDirectory: URL? = nil,
    appData: (@Sendable (String, String, Data) throws -> Data)? = nil,
    relay: (@Sendable (_ machine: String, _ request: Data) throws -> Data)? = nil,
    localMachine: String? = nil,
    liveOutput: (@Sendable (Data) -> Void)? = nil,
    cancellation: HSRCancellationToken = HSRCancellationToken()
  ) {
    self.liveOutput = liveOutput
    self.relay = relay
    self.localMachine = localMachine
    self.workFolder = workFolder.standardizedFileURL.resolvingSymlinksInPath()
    self.timeoutSeconds = max(1, timeoutSeconds)
    files = HSRFileSystem(root: workFolder) { cancellation.isCancelled }
    if let pluginDirectory { pluginDirectories = [pluginDirectory] }
    else if let configured = ProcessInfo.processInfo.environment["HARMONY_HSR_PLUGIN_DIRECTORY"] {
      pluginDirectories = [URL(filePath: configured)]
    } else {
      pluginDirectories = Self.installedPluginDirectories
    }
    self.appData = appData
    self.cancellation = cancellation
  }

  /// Decodes and executes one bounded capability request from a script.
  /// App plugins it calls are loaded for this request alone.
  public func respond(to bytes: Data) -> Data {
    respond(to: bytes, fromApp: nil, plugins: HSRPluginModuleSession(known: [:]))
  }

  /// Decodes and executes one bounded capability request from a script whose
  /// run keeps its App plugins' parsed modules in `plugins`
  /// (PLUGIN_ARCHITECTURE.md, Loading modules).
  public func respond(to bytes: Data, plugins: HSRPluginModuleSession) -> Data {
    respond(to: bytes, fromApp: nil, plugins: plugins)
  }

  /// Decodes and executes one bounded capability request. `app` is the App
  /// whose HSR plugin made it, nil for the script: only App plugins may run
  /// host processes (PLUGIN_ARCHITECTURE.md, Host processes).
  private func respond(to bytes: Data, fromApp app: String?, plugins: HSRPluginModuleSession) -> Data {
    do {
      guard !cancellation.isCancelled else { throw HSRCapabilityError.cancelled }
      guard bytes.count <= 256 * 1024 else { throw HSRCapabilityError.requestTooLarge }
      let request = try JSONDecoder().decode(HSRHostRequest.self, from: bytes)
      if let machine = request.on, machine != localMachine {
        // Another machine's: its host runs it as a script's call, so it may
        // never run host processes (PLUGIN_ARCHITECTURE.md, Calls on another
        // machine).
        guard let relay else { throw HSRCapabilityError.cannotForward(machine) }
        var forwarded = request
        forwarded.on = nil
        return try relay(machine, try JSONEncoder().encode(forwarded))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("files.") {
        return try JSONEncoder().encode(HSRHostResponse(payload: try files.serve(request.operation, request.payload), error: nil))
      }
      if request.plugin == "HSR", request.operation == "text.replace" {
        let replacements = try JSONDecoder().decode([HSRTextReplacement].self, from: request.payload)
        return try JSONEncoder().encode(HSRHostResponse.success(try StringReplaceBatch.apply(replacements, in: files)))
      }
      if request.plugin == "HSR", request.operation == "tools.app" {
        let apps = try JSONDecoder().decode([String].self, from: request.payload)
        return try JSONEncoder().encode(HSRHostResponse.success(try appTools(apps.first ?? "")))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("tools.aws") {
        let arguments = try JSONDecoder().decode([String].self, from: request.payload)
        return try JSONEncoder().encode(HSRHostResponse(payload: try HSRAWSDiscovery.answer(request.operation, arguments), error: nil))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("tools.") {
        return try JSONEncoder().encode(HSRHostResponse.success(try Self.tools(request.operation, request.payload)))
      }
      if request.plugin == "HSR",
         request.operation.hasPrefix("appData.") || request.operation.hasPrefix("pages.")
           || request.operation.hasPrefix("hooks.") || request.operation.hasPrefix("runs.")
           || request.operation.hasPrefix("agents.") || request.operation == "models.list"
           || request.operation.hasPrefix("librarian.")
      {
        guard let appData else { throw HSRCapabilityError.appDataUnavailable }
        let needsApp = ["appData.", "hooks.", "runs."].contains { request.operation.hasPrefix($0) }
        if needsApp, request.appID == nil {
          throw HSRCapabilityError.appDataUnavailable
        }
        let value = try appData(request.appID ?? "", request.operation, request.payload)
        return try JSONEncoder().encode(HSRHostResponse(payload: value, error: nil))
      }
      if request.plugin == "HSR", request.operation == "process.run" {
        guard let app else { throw HSRCapabilityError.processNotAllowed }
        let process = try JSONDecoder().decode(HSRProcessRequest.self, from: request.payload)
        return try JSONEncoder().encode(HSRHostResponse.success(run(process, for: app)))
      }
      var failure: Error?
      for directory in pluginDirectories {
        do {
          return try HSRPluginRegistry.call(
            appID: request.plugin, component: request.component,
            operation: request.operation, payload: request.payload,
            directory: directory, modules: plugins,
            hostCall: { respond(to: $0, fromApp: request.plugin, plugins: plugins) },
            cancellation: cancellation)
        } catch HSRAppPackageError.notInstalled(let id) {
          failure = HSRCapabilityError.appNotEnabled(id)
        } catch { failure = error }
      }
      throw failure ?? HSRCapabilityError.appNotEnabled(request.plugin)
    } catch {
      return HSRHostResponse.encodedFailure(error)
    }
  }

  /// Every function of the App `app`: the tool list's entries of the script
  /// module its `.hsr` names (`hsr` is the base runtime, `HSR`).
  private func appTools(_ app: String) throws -> [HSRToolInfo] {
    var module = app == "hsr" ? "HSR" : nil
    if module == nil {
      for directory in pluginDirectories {
        do {
          module = try HSRPluginRegistry.package(app, in: directory).module
          break
        } catch HSRAppPackageError.notInstalled {
          continue
        }
      }
    }
    guard let module else { throw HSRCapabilityError.appNotEnabled(app) }
    return HSRToolList.all.filter { $0.plugin == module }.map {
      HSRToolInfo(name: $0.name, plugin: $0.plugin, header: $0.header, description: $0.description)
    }
  }

  /// Tool search and description, from the tool list (PLUGIN_ARCHITECTURE.md,
  /// Tool discovery): `tools.search` takes one query, `tools.describe` the
  /// names to describe; unknown names are left out.
  private static func tools(_ operation: String, _ payload: Data) throws -> [HSRToolInfo] {
    let arguments = try JSONDecoder().decode([String].self, from: payload)
    let found: [HSRTool]
    switch operation {
    case "tools.search": found = HSRToolList.search(arguments.first ?? "")
    case "tools.describe": found = arguments.compactMap(HSRToolList.tool(named:))
    default: throw HSRCapabilityError.unsupportedOperation(plugin: "HSR", operation: operation)
    }
    return found.map {
      HSRToolInfo(name: $0.name, plugin: $0.plugin, header: $0.header, description: $0.description)
    }
  }

  /// Runs `request` for the HSR plugin of `app` (PLUGIN_ARCHITECTURE.md,
  /// Host processes): the executable by name, the argument array as given
  /// (never through a shell), in a folder inside the Work folder.
  private func run(_ request: HSRProcessRequest, for app: String) throws -> HSRCommandResult {
    let directory = try folder(request.directory)
    let executable: URL
    switch request.executable {
    case "swift": executable = try Self.swiftExecutable()
    case "cairn": executable = try Self.cairnExecutable()
    default: executable = try Self.executable(named: try safeName(request.executable))
    }
    var environment = Self.safeEnvironment
    for name in Self.inheritedCredentials[app] ?? [] {
      if let value = ProcessInfo.processInfo.environment[name] { environment[name] = value }
    }
    for (name, value) in request.environment ?? [:] { environment[try safeName(name)] = value }
    let seconds = min(timeoutSeconds, max(1, request.timeoutSeconds ?? timeoutSeconds))
    return try execute(
      executable, arguments: request.arguments, in: directory, environment: environment, input: request.input,
      timeoutSeconds: seconds)
  }

  /// A folder inside the Work folder.
  private func folder(_ path: String?) throws -> URL {
    let folder = try files.url(path ?? ".", allowRoot: true)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory),
          isDirectory.boolValue
    else { throw HSRCapabilityError.packageDirectoryMissing(path ?? ".") }
    return folder
  }

  private func execute(
    _ executable: URL, arguments: [String], in directory: URL, environment: [String: String], input: Data?,
    timeoutSeconds: Int64
  ) throws -> HSRCommandResult {
    let outputURL = URL.temporaryDirectory.appending(path: "harmony-hsr-\(UUID().uuidString).log")
    guard FileManager.default.createFile(atPath: outputURL.path(percentEncoded: false), contents: nil) else {
      throw HSRCapabilityError.outputUnavailable
    }
    let result: HSRCommandResult
    do {
      result = try capture(
        executable, arguments: arguments, in: directory, environment: environment, input: input,
        timeoutSeconds: timeoutSeconds, into: outputURL)
    } catch {
      throw HSRCleanup.error(after: error, doing: "removing \(outputURL.lastPathComponent)") {
        try FileManager.default.removeItem(at: outputURL)
      }
    }
    try FileManager.default.removeItem(at: outputURL)
    return result
  }

  /// Runs `executable`, which writes its output to the file at `outputURL`,
  /// and reads the output back.
  private func capture(
    _ executable: URL, arguments: [String], in directory: URL, environment: [String: String], input: Data?,
    timeoutSeconds: Int64, into outputURL: URL
  ) throws -> HSRCommandResult {
    let output = try FileHandle(forWritingTo: outputURL)
    let process = Process()
    let inputPipe = input.map { _ in Pipe() }
    process.executableURL = executable
    process.currentDirectoryURL = directory
    process.arguments = arguments
    process.standardInput = inputPipe?.fileHandleForReading ?? FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = output
    process.environment = environment
    do { try process.run() }
    catch {
      let failure = HSRCapabilityError.couldNotStart(executable.lastPathComponent, error.localizedDescription)
      guard let inputPipe else { throw Self.close(output, after: failure) }
      let writerFailure = HSRCleanup.error(after: failure, doing: "closing process stdin writer") {
        try inputPipe.fileHandleForWriting.close()
      }
      let readerFailure = HSRCleanup.error(after: writerFailure, doing: "closing process stdin reader") {
        try inputPipe.fileHandleForReading.close()
      }
      throw Self.close(output, after: readerFailure)
    }

    if let input, let inputPipe {
      do {
        try inputPipe.fileHandleForReading.close()
        try inputPipe.fileHandleForWriting.write(contentsOf: input)
        try inputPipe.fileHandleForWriting.close()
      } catch {
        process.terminate()
        process.waitUntilExit()
        let writerFailure = HSRCleanup.error(after: error, doing: "closing process stdin writer") {
          try inputPipe.fileHandleForWriting.close()
        }
        let readerFailure = HSRCleanup.error(after: writerFailure, doing: "closing process stdin reader") {
          try inputPipe.fileHandleForReading.close()
        }
        throw Self.close(output, after: readerFailure)
      }
    }

    let deadline = ContinuousClock().now + .seconds(timeoutSeconds)
    var outputExceeded = false
    // The process's output as it comes, for the live output.
    let follower: FileHandle?
    if liveOutput != nil {
      do { follower = try FileHandle(forReadingFrom: outputURL) } catch {
        process.terminate()
        process.waitUntilExit()
        throw Self.close(output, after: error)
      }
    } else {
      follower = nil
    }
    defer {
      if let follower {
        do { try follower.close() } catch {
          liveOutput?(Data("[The live output of \(executable.lastPathComponent) could not be closed: \(error)]\n".utf8))
        }
      }
    }
    func forward() {
      guard let follower, let liveOutput else { return }
      let chunk = follower.availableData
      if !chunk.isEmpty { liveOutput(chunk) }
    }
    while process.isRunning {
      forward()
      if cancellation.isCancelled {
        process.terminate()
        process.waitUntilExit()
        throw Self.close(output, after: HSRCapabilityError.cancelled)
      }
      let size: Int
      do {
        size = (try FileManager.default.attributesOfItem(atPath: outputURL.path(percentEncoded: false))[.size] as? NSNumber)?.intValue ?? 0
      } catch {
        process.terminate()
        process.waitUntilExit()
        throw Self.close(output, after: error)
      }
      if size > Self.maximumCapturedOutputBytes {
        outputExceeded = true
        process.terminate()
        break
      }
      if ContinuousClock().now >= deadline {
        process.terminate()
        process.waitUntilExit()
        throw Self.close(output, after: HSRCapabilityError.timedOut(executable.lastPathComponent, timeoutSeconds))
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
    process.waitUntilExit()
    forward()
    try output.close()
    let data = try Data(contentsOf: outputURL)
    let tail = data.suffix(Self.maximumResultBytes)
    let prefix = data.count > tail.count || outputExceeded ? "[Earlier output omitted.\n" : ""
    return HSRCommandResult(exitCode: process.terminationStatus, output: prefix + String(decoding: tail, as: UTF8.self))
  }

  /// Closes the captured-output file on a path that is already failing with
  /// `failure`, and answers the error to throw.
  private static func close(_ output: FileHandle, after failure: any Error) -> any Error {
    HSRCleanup.error(after: failure, doing: "closing the captured output") { try output.close() }
  }

  private func safeName(_ value: String) throws -> String {
    guard !value.isEmpty, value.utf8.allSatisfy({
      ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 46 || $0 == 95
    }) else { throw HSRCapabilityError.invalidName(value) }
    return value
  }

  private static let maximumCapturedOutputBytes = 32 * 1024 * 1024
  private static let maximumResultBytes = 1024 * 1024

  /// Where plugins are: `~/.harmony/plugins` only, where the app keeps every
  /// enabled App the server publishes (PLUGIN_ARCHITECTURE.md, Every device
  /// has every App). No App is built into the program.
  private static let installedPluginDirectories: [URL] = [
    URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
      .appending(path: ".harmony/plugins", directoryHint: .isDirectory)
  ]

  /// The computer's own credential variables an App's host processes
  /// inherit, by App id: a cloud CLI signs in from them, so a script never
  /// passes a credential and none ever shows in a process's arguments.
  /// Every other App's processes get only the safe environment.
  private static let inheritedCredentials: [String: [String]] = [
    "acs": [HSRACSCommandLine.addressVariable, HSRACSCommandLine.tokenVariable],
    "aws": [
      "AWS_PROFILE", "AWS_REGION", "AWS_DEFAULT_REGION", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY",
      "AWS_SESSION_TOKEN", "AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE", "AWS_CA_BUNDLE",
    ],
  ]

  private static var safeEnvironment: [String: String] {
    var environment: [String: String] = [:]
    if let home = ProcessInfo.processInfo.environment["HOME"] { environment["HOME"] = home }
    if let path = ProcessInfo.processInfo.environment["PATH"] { environment["PATH"] = path }
    if let temporary = ProcessInfo.processInfo.environment["TMPDIR"] { environment["TMPDIR"] = temporary }
    environment["LANG"] = "en_US.UTF-8"
    return environment
  }

  private static func executable(named name: String) throws -> URL {
    guard let found = executableOnPath(named: name) else { throw HSRCapabilityError.executableUnavailable(name) }
    return found
  }

  /// The first executable called `name` in a `PATH` folder or, for a
  /// launch agent whose `PATH` is the system's alone, in a usual install
  /// folder (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`); nil
  /// when there is none.
  private static func executableOnPath(named name: String) -> URL? {
    let installFolders = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
    let folders = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init) + installFolders
    for path in folders {
      let candidate = URL(filePath: String(path)).appending(path: name)
      if FileManager.default.isExecutableFile(atPath: candidate.path(percentEncoded: false)) { return candidate }
    }
    return nil
  }

  private static func swiftExecutable() throws -> URL {
    try HSRScriptCompiler.locateSwift()
  }

  private static func cairnExecutable() throws -> URL {
    if let path = ProcessInfo.processInfo.environment["HARMONY_CAIRN_EXECUTABLE"] {
      let executable = URL(filePath: path)
      if FileManager.default.isExecutableFile(atPath: executable.path(percentEncoded: false)) { return executable }
    }
    if let path = executableOnPath(named: "cairn") { return path }
    let installed = URL.homeDirectory.appending(path: "Applications/Cairn.app/Contents/Helpers/cairn")
    guard FileManager.default.isExecutableFile(atPath: installed.path(percentEncoded: false)) else {
      throw HSRCapabilityError.executableUnavailable("cairn")
    }
    return installed
  }
}

public enum HSRCapabilityError: Error, Equatable, Sendable, LocalizedError {
  case requestTooLarge
  case pluginUnavailable(String)
  case unsupportedOperation(plugin: String, operation: String)
  case packageDirectoryMissing(String)
  case packageManifestMissing(String, String)
  case invalidName(String)
  case processNotAllowed
  case appNotEnabled(String)
  case cannotForward(String)
  case executableUnavailable(String)
  case couldNotStart(String, String)
  case timedOut(String, Int64)
  case outputUnavailable
  case appDataUnavailable
  case cancelled

  public var errorDescription: String? {
    switch self {
    case .requestTooLarge: "The HSR request exceeded its size limit."
    case .pluginUnavailable(let plugin): "The HSR plugin is unavailable: \(plugin)."
    case .unsupportedOperation(let plugin, let operation): "\(plugin) does not support the operation \(operation)."
    case .packageDirectoryMissing(let path): "There is no package folder at \(path)."
    case .packageManifestMissing(let manifest, let path): "\(manifest) is missing from \(path)."
    case .invalidName(let value): "The name is invalid: \(value)."
    case .processNotAllowed: "Only an App's HSR plugin can run host processes; a script cannot."
    case .appNotEnabled(let app): "\(app) is not enabled on this device."
    case .cannotForward(let machine): "This computer cannot send calls to machine \(machine)."
    case .executableUnavailable(let name): "The required tool is unavailable: \(name)."
    case .couldNotStart(let name, let reason): "Could not start \(name): \(reason)"
    case .timedOut(let name, let seconds): "\(name) exceeded its \(seconds)-second time limit."
    case .outputUnavailable: "Harmony could not create a temporary tool output file."
    case .appDataUnavailable: "The App's KwiftDB connection is unavailable."
    case .cancelled: "The HSR operation was cancelled."
    }
  }
}
#endif
