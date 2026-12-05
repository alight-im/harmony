#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage

/// Routes the guest's stable HSR ABI: the base runtime's own operations, and
/// calls to enabled Apps' HSR plugins. Only App plugins may run host
/// processes; a script gets no Process, shell or command capability.
public struct HSRCapabilityRouter: Sendable {
  public let workFolder: URL
  public let timeoutSeconds: Int64
  private let files: HSRFileSystem
  private let pluginDirectories: [URL]
  /// The installed Apps' interfaces when the caller already read them
  /// (``HSRScriptCompiler/installedApps()`` keeps them); nil to read
  /// them from ``pluginDirectories`` for each discovery call.
  private let installedApps: HSRInstalledApps.Reading?
  /// Present only on the router that runs an authenticated local Work script.
  private let botData: (@Sendable (Data) throws -> Data)?
  private let appData: (@Sendable (String, String, Data) throws -> Data)?
  /// Sends a request to another machine and answers its HSR answer
  /// (PLUGIN_ARCHITECTURE.md, Calls on another machine); nil where calls
  /// cannot be forwarded.
  private let relay: (@Sendable (_ machine: String, _ request: Data) throws -> Data)?
  /// This computer's machine id: a request `on` it runs here.
  private let localMachine: String?
  /// Hears the live output of the run: what the script shows and what the
  /// host processes its App plugins run print, as it comes (docs/DATA.md,
  /// Background jobs); nil when nobody follows it.
  public let liveOutput: (@Sendable (Data) -> Void)?
  /// Hears each list the script shows the person (PLUGIN_ARCHITECTURE.md,
  /// Showing results); nil where nobody can see one.
  private let shows: (@Sendable (HSRShownList) throws -> Void)?
  /// Launches the Work folder's skill of a name (PLUGIN_ARCHITECTURE.md,
  /// Skills); nil where no model would read it.
  private let launchesSkill: (@Sendable (String) throws -> Void)?
  public let cancellation: HSRCancellationToken

  private static func validateToolbox(_ name: String, action: String, payload: Data) throws {
    let files = name == "file-toolbox"
    let limit = files && action == "pdf" ? 18 * 1024 : 4096
    guard action.utf8.count <= 24, payload.count <= limit else { throw HSRCapabilityError.requestTooLarge }
    if files {
      try HSRWire.decode(HSRFileToolboxRequest.self, from: payload).validate(operation: action)
    } else {
      try HSRWire.decode(HSRVideoRequest.self, from: payload).validate(operation: action)
    }
  }

  /// Creates a host. Forwarded calls and App-only hosts must omit `botData`.
  /// False for a Bot's call: no App may run a program for it.
  private let runsPrograms: Bool

  private static let scriptOperations: Set<String> = [
    "cloud.perform", "reviews.list", "reviews.read", "reviews.request", "serviceHooks.list", "serviceHooks.read",
  ]

  public init(
    workFolder: URL, timeoutSeconds: Int64, pluginDirectory: URL? = nil,
    botData: (@Sendable (Data) throws -> Data)? = nil,
    appData: (@Sendable (String, String, Data) throws -> Data)? = nil,
    relay: (@Sendable (_ machine: String, _ request: Data) throws -> Data)? = nil,
    localMachine: String? = nil,
    liveOutput: (@Sendable (Data) -> Void)? = nil,
    cancellation: HSRCancellationToken = HSRCancellationToken(),
    installedApps: HSRInstalledApps.Reading? = nil,
    runsPrograms: Bool = true,
    shows: (@Sendable (HSRShownList) throws -> Void)? = nil,
    launchesSkill: (@Sendable (String) throws -> Void)? = nil
  ) {
    self.launchesSkill = launchesSkill
    self.shows = shows
    self.runsPrograms = runsPrograms
    self.installedApps = installedApps
    self.liveOutput = liveOutput
    self.relay = relay
    self.localMachine = localMachine
    self.workFolder = workFolder.standardizedFileURL.resolvingSymlinksInPath()
    self.timeoutSeconds = max(1, timeoutSeconds)
    files = HSRFileSystem(root: workFolder) { cancellation.isCancelled }
    pluginDirectories = pluginDirectory.map { [$0] } ?? HSRInstalledApps.directories
    self.botData = botData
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
  /// host processes (PLUGIN_ARCHITECTURE.md, Host processes), and only the
  /// ACS App's plugin reaches the computer's ACS sign-in. `app` is set by
  /// this host alone, from the plugin it loaded, never from a request.
  func respond(to bytes: Data, fromApp app: String?, plugins: HSRPluginModuleSession) -> Data {
    do {
      guard !cancellation.isCancelled else { throw HSRCapabilityError.cancelled }
      guard bytes.count <= 256 * 1024 else { throw HSRCapabilityError.requestTooLarge }
      let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
      // Only local scripts and the authenticated Work UI enter the plugin.
      // A loaded plugin can only return to its own named host operations.
      if request.plugin == "video-toolbox" || request.plugin == "file-toolbox" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin,
              runsPrograms, appData != nil else {
          throw HSRCapabilityError.pluginUnavailable(request.plugin)
        }
        try Self.validateToolbox(request.plugin, action: request.operation, payload: request.payload)
      }
      if app == "video-toolbox" || app == "file-toolbox"
        || (request.plugin == "HSR" && (request.operation.hasPrefix("video.") || request.operation.hasPrefix("fileToolbox."))) {
        let files = request.operation.hasPrefix("fileToolbox.")
        let prefix = files ? "fileToolbox." : "video."
        let name = files ? "file-toolbox" : "video-toolbox"
        guard app == name, request.plugin == "HSR", request.operation.hasPrefix(prefix),
              request.appID == app, request.component == .plugin, request.on == nil, runsPrograms, let appData else {
          throw HSRCapabilityError.pluginUnavailable(name)
        }
        let action = String(request.operation.dropFirst(prefix.count))
        try Self.validateToolbox(name, action: action, payload: request.payload)
        let payload = try appData(name, request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: payload, error: nil))
      }
      // Only a local script may ask the installed Clock App. A relayed call,
      // helper or another App cannot borrow the user's alarm permissions.
      if request.plugin == "clock" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin, botData != nil else {
          throw HSRCapabilityError.pluginUnavailable("clock")
        }
      }
      if request.plugin == "HSR", request.operation.hasPrefix("clock.") {
        guard app == "clock", request.on == nil, request.component == .plugin, botData != nil, let appData else {
          throw HSRCapabilityError.pluginUnavailable("clock")
        }
        let response = try appData("clock", request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: response, error: nil))
      }
      // Only a local Work script can address the account's private Bot threads.
      // An App cannot inherit that privilege by omitting its appID or relaying.
      // Likewise, only the local script can enter the board plugin, whose sole
      // capability is the authenticated host's board operation set.
      if request.plugin == "aven-boards" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin, botData != nil else {
          throw HSRCapabilityError.pluginUnavailable("aven-boards")
        }
      }
      if app == "aven-boards" || (request.plugin == "HSR" && request.operation.hasPrefix("boards.")) {
        guard app == "aven-boards", request.plugin == "HSR", request.operation.hasPrefix("boards."),
              request.on == nil, request.component == .plugin, botData != nil, let appData else {
          throw HSRCapabilityError.pluginUnavailable("aven-boards")
        }
        let value = try appData("aven-boards", request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: value, error: nil))
      }
      if request.plugin == "HSR", request.operation == "bots.perform" {
        guard app == nil, request.appID == nil, request.on == nil, let botData else {
          throw HSRCapabilityError.appDataUnavailable
        }
        let value = try botData(request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: value, error: nil))
      }
      // Only a local script may enter the account plugin. Restrict its
      // capabilities before forwarding and never trust a supplied app ID.
      if request.plugin == "alight-account" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin else {
          throw HSRCapabilityError.pluginUnavailable("alight-account")
        }
      }
      if app == "alight-account" || (request.plugin == "HSR" && request.operation.hasPrefix("alightAccount.")) {
        guard app == "alight-account", request.plugin == "HSR", request.operation.hasPrefix("alightAccount."),
              request.on == nil, request.component == .plugin, let appData else {
          throw HSRCapabilityError.pluginUnavailable("alight-account")
        }
        let payload = try HSRWire.decode(Data.self, from: request.payload)
        let value = try appData("alight-account", request.operation, payload)
        return try HSRWire.encode(HSRHostResponse.success(value))
      }
      // Only a local Work script may open Mail. A third-party plugin cannot
      // invoke it indirectly or relay a request to another desktop.
      if request.plugin == "mail" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin else {
          throw HSRCapabilityError.pluginUnavailable("mail")
        }
      }
      if request.plugin == "HSR", request.operation.hasPrefix("mail.") {
        guard app == "mail", request.on == nil, request.component == .plugin, let appData else {
          throw HSRCapabilityError.pluginUnavailable("mail")
        }
        let payload = try HSRWire.decode(Data.self, from: request.payload)
        let value = try appData("mail", request.operation, payload)
        return try HSRWire.encode(HSRHostResponse.success(value))
      }
      // Only a local script may enter the account plugin. Restrict its
      // capabilities before forwarding and never trust a supplied app ID.
      if request.plugin == "alight-account" {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin else {
          throw HSRCapabilityError.pluginUnavailable("alight-account")
        }
      }
      if app == "alight-account" || (request.plugin == "HSR" && request.operation.hasPrefix("alightAccount.")) {
        guard app == "alight-account", request.plugin == "HSR", request.operation.hasPrefix("alightAccount."),
              request.on == nil, request.component == .plugin, let appData else {
          throw HSRCapabilityError.pluginUnavailable("alight-account")
        }
        let payload = try HSRWire.decode(Data.self, from: request.payload)
        let value = try appData("alight-account", request.operation, payload)
        return try HSRWire.encode(HSRHostResponse.success(value))
      }
      // Forwarding strips the destination before this host sees the request.
      // Only a local Work script has the host's local-call capability.
      if request.plugin == "HSR", Self.scriptOperations.contains(request.operation) {
        guard app == nil, request.appID == nil, request.on == nil, request.component == .plugin,
              botData != nil, let appData else { throw HSRCapabilityError.appDataUnavailable }
        let payload = try appData("", request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: payload, error: nil))
      }
      if let machine = request.on, machine != localMachine {
        // Another machine's: its host runs it as a script's call, so it may
        // never run host processes (PLUGIN_ARCHITECTURE.md, Calls on another
        // machine).
        guard let relay else { throw HSRCapabilityError.cannotForward(machine) }
        var forwarded = request
        forwarded.on = nil
        return try relay(machine, try HSRWire.encode(forwarded))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("files.") {
        return try HSRWire.encode(HSRHostResponse(payload: try files.serve(request.operation, request.payload), error: nil))
      }
      if request.plugin == "HSR", request.operation == "text.applyPatchV4A" {
        let patch = try HSRWire.decode([String].self, from: request.payload).first ?? ""
        return try HSRWire.encode(HSRHostResponse.success(try HSRApplyPatchV4A.apply(patch, in: files)))
      }
      if request.plugin == "HSR", request.operation == "text.replace" {
        let replacements = try HSRWire.decode([HSRTextReplacement].self, from: request.payload)
        return try HSRWire.encode(HSRHostResponse.success(try StringReplaceBatch.apply(replacements, in: files)))
      }
      if request.plugin == "HSR", request.operation == "show" {
        // Only the script speaks to the person; a plugin answers the script.
        guard app == nil, request.appID == nil else { throw HSRCapabilityError.showNotAllowed }
        let list = try HSRWire.decode(HSRShownList.self, from: request.payload)
        try shows?(list)
        return try HSRWire.encode(HSRHostResponse.success(shows != nil))
      }
      if request.plugin == "HSR", request.operation == "skills.launch" {
        // A skill instructs the model, so only its own script launches one.
        guard app == nil, request.appID == nil, let launchesSkill else { throw HSRCapabilityError.skillNotAllowed }
        guard let name = try HSRWire.decode([String].self, from: request.payload).first else {
          throw HSRCapabilityError.invalidName("")
        }
        try launchesSkill(name)
        return try HSRWire.encode(HSRHostResponse.success(true))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("tools.") {
        // Tool discovery finds what this computer's Apps provide
        // (PLUGIN_ARCHITECTURE.md, Tool discovery).
        let arguments = try HSRWire.decode([String].self, from: request.payload)
        let installed = try installedApps ?? HSRInstalledApps.read(in: pluginDirectories)
        let project = try HSRProjectExtensions(workFolder: workFolder, installed: installed)
        let catalog = HSRToolCatalog(installed, project: project)
        return try HSRWire.encode(HSRHostResponse(payload: try catalog.answer(request.operation, arguments), error: nil))
      }
      if request.plugin == "HSR",
         request.operation.hasPrefix("appData.") || request.operation.hasPrefix("pages.")
           || request.operation.hasPrefix("hooks.") || request.operation.hasPrefix("runs.")
           || request.operation == "browser.run" || request.operation.hasPrefix("agents.") || request.operation == "models.list"
           || request.operation.hasPrefix("librarian.") || request.operation.hasPrefix("settings.")
      {
        guard let appData else { throw HSRCapabilityError.appDataUnavailable }
        let needsApp = ["appData.", "hooks.", "runs."].contains { request.operation.hasPrefix($0) }
        if needsApp, request.appID == nil {
          throw HSRCapabilityError.appDataUnavailable
        }
        let value = try appData(request.appID ?? "", request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse(payload: value, error: nil))
      }
      if request.plugin == "HSR", request.operation == "hostTools" {
        // Required host tools (PLUGIN_ARCHITECTURE.md): checked live, here.
        let app = try HSRWire.decode([String].self, from: request.payload).first
        let installed = try (installedApps ?? HSRInstalledApps.read(in: pluginDirectories)).interfaces
        return try HSRWire.encode(HSRHostResponse.success(HSRHostTools.statuses(of: installed, app: app)))
      }
      if request.plugin == "HSR", request.operation.hasPrefix("acs.") {
        // Only the installed ACS plugin gets this capability. The app ID
        // in a script's payload is never proof of which plugin called us.
        guard app == "acs", let appData else { throw HSRCapabilityError.pluginUnavailable("acs") }
        let value = try appData("acs", request.operation, request.payload)
        return try HSRWire.encode(HSRHostResponse.success(value))
      }
      if request.plugin == "HSR", request.operation == "kcode.downloadRuntime" {
        // The script's embedded appID cannot authorize an archive export.
        guard app == "kcode" else { throw HSRCapabilityError.processNotAllowed }
        guard runsPrograms else { throw HSRCapabilityError.botProcess }
        let export = try HSRWire.decode(HSRKCode.DownloadRuntime.self, from: request.payload)
        let process = try runtimeExport(export)
        return try HSRWire.encode(HSRHostResponse.success(run(process, for: "kcode")))
      }
      if request.plugin == "HSR", request.operation == "process.run" {
        guard let app, app != "acs", app != "mail" else { throw HSRCapabilityError.processNotAllowed }
        guard app != "clock" else { throw HSRCapabilityError.processNotAllowed }
        let process = try HSRWire.decode(HSRProcessRequest.self, from: request.payload)
        // A program runs as the person, outside every folder, so a Bot gets
        // only the runs the App marks as reading.
        guard runsPrograms || process.readOnly == true else { throw HSRCapabilityError.botProcess }
        return try HSRWire.encode(HSRHostResponse.success(run(process, for: app)))
      }
      if request.plugin == "HSR" {
        throw HSRCapabilityError.unsupportedOperation(plugin: request.plugin, operation: request.operation)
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

  /// Runs `request` for the HSR plugin of `app` (PLUGIN_ARCHITECTURE.md,
  /// Host processes): the executable by name, the argument array as given
  /// (never through a shell), in a folder inside the Work folder.
  func run(_ request: HSRProcessRequest, for app: String) throws -> HSRCommandResult {
    let directory = try folder(request.directory)
    let executable = try Self.executable(named: try safeName(request.executable))
    var environment = Self.safeEnvironment
    for name in Self.inheritedCredentials[app] ?? [] {
      if let value = ProcessInfo.processInfo.environment[name] { environment[name] = value }
    }
    for (name, value) in request.environment ?? [:] { environment[try safeName(name)] = value }
    let seconds = min(timeoutSeconds, max(1, request.timeoutSeconds ?? timeoutSeconds))
    let live = request.showsOutput == false ? nil : liveOutput
    guard request.inputAsFile == true, let input = request.input else {
      return try execute(
        executable, arguments: request.arguments, in: directory, environment: environment, input: request.input,
        timeoutSeconds: seconds, liveOutput: live)
    }
    // The input as a file only the person can read, named in the arguments.
    let file = URL.temporaryDirectory.appending(path: "harmony-hsr-input-\(UUID().uuidString)")
    guard FileManager.default.createFile(
      atPath: file.path(percentEncoded: false), contents: input, attributes: [.posixPermissions: 0o600])
    else { throw HSRCapabilityError.inputFileUnavailable }
    let arguments = request.arguments.map {
      $0.replacingOccurrences(of: HSRProcessRequest.inputFilePlaceholder, with: file.path(percentEncoded: false))
    }
    let result: HSRCommandResult
    do {
      result = try execute(
        executable, arguments: arguments, in: directory, environment: environment, input: nil,
        timeoutSeconds: seconds, liveOutput: live)
    } catch {
      throw HSRCleanup.error(after: error, doing: "removing \(file.lastPathComponent)") {
        try FileManager.default.removeItem(at: file)
      }
    }
    try FileManager.default.removeItem(at: file)
    return result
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
    timeoutSeconds: Int64, liveOutput: (@Sendable (Data) -> Void)?
  ) throws -> HSRCommandResult {
    let outputURL = URL.temporaryDirectory.appending(path: "harmony-hsr-\(UUID().uuidString).log")
    guard FileManager.default.createFile(atPath: outputURL.path(percentEncoded: false), contents: nil) else {
      throw HSRCapabilityError.outputUnavailable
    }
    let result: HSRCommandResult
    do {
      result = try capture(
        executable, arguments: arguments, in: directory, environment: environment, input: input,
        timeoutSeconds: timeoutSeconds, into: outputURL, liveOutput: liveOutput)
    } catch {
      throw HSRCleanup.error(after: error, doing: "removing \(outputURL.lastPathComponent)") {
        try FileManager.default.removeItem(at: outputURL)
      }
    }
    try FileManager.default.removeItem(at: outputURL)
    return result
  }

  /// Runs `executable`, which writes its output to the file at `outputURL`,
  /// and reads the output back; `liveOutput` hears it as it comes.
  private func capture(
    _ executable: URL, arguments: [String], in directory: URL, environment: [String: String], input: Data?,
    timeoutSeconds: Int64, into outputURL: URL, liveOutput: (@Sendable (Data) -> Void)?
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
    guard HSRAppPackage.isValidHostTool(value) else { throw HSRCapabilityError.invalidName(value) }
    return value
  }

  private static let maximumCapturedOutputBytes = 32 * 1024 * 1024
  private static let maximumResultBytes = 1024 * 1024

  /// Where plugins are: `~/.harmony/plugins` only, where the app keeps every
  /// enabled App the server publishes (PLUGIN_ARCHITECTURE.md, Every device
  /// has every App). No App is built into the program.
  /// The computer's own credential variables an App's host processes
  /// inherit, by App id: a cloud CLI signs in from them, so a script never
  /// passes a credential and none ever shows in a process's arguments.
  /// Every other App's processes get only the safe environment.
  private static let inheritedCredentials: [String: [String]] = [
    "aws": [
      "AWS_PROFILE", "AWS_REGION", "AWS_DEFAULT_REGION", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY",
      "AWS_SESSION_TOKEN", "AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE", "AWS_CA_BUNDLE",
    ],
  ]

  /// swiftly's and rustup's own variables, which hold folders, never secrets.
  private static let toolchainManagerVariables = [
    "SWIFTLY_HOME_DIR", "SWIFTLY_BIN_DIR", "SWIFTLY_TOOLCHAINS_DIR", "RUSTUP_HOME", "CARGO_HOME", "RUSTUP_TOOLCHAIN",
  ]

  private static var safeEnvironment: [String: String] {
    var environment: [String: String] = [:]
    // The person's login environment, so a tool means what it means in their
    // terminal (HSRLoginEnvironment).
    let login = HSRLoginEnvironment.values
    if let home = login["HOME"] { environment["HOME"] = home }
    if let path = login["PATH"] { environment["PATH"] = path }
    if let temporary = login["TMPDIR"] { environment["TMPDIR"] = temporary }
    // Where the person's toolchain managers keep their toolchains, when not
    // in their usual folders: `swiftly run` and `rustup run` read them.
    for name in toolchainManagerVariables { if let value = login[name] { environment[name] = value } }
    environment["LANG"] = "en_US.UTF-8"
    return environment
  }

  private static func executable(named name: String) throws -> URL {
    guard let found = HSRHostTools.locate(name) else { throw HSRCapabilityError.executableUnavailable(name) }
    return found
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
  case showNotAllowed
  case skillNotAllowed
  case botProcess
  case appNotEnabled(String)
  case cannotForward(String)
  case executableUnavailable(String)
  case couldNotStart(String, String)
  case timedOut(String, Int64)
  case outputUnavailable
  case inputFileUnavailable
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
    case .showNotAllowed: "Only a script can show the person a list; an App's HSR plugin answers the script instead."
    case .skillNotAllowed: "Only a script of the conversation, on the computer its Work folder is on, can launch a skill."
    case .processNotAllowed: "Only an App's HSR plugin can run host processes; a script cannot."
    case .botProcess: "A Bot can only use tools marked read only, and this one isn't."
    case .appNotEnabled(let app): "\(app) is not enabled on this device."
    case .cannotForward(let machine): "This computer cannot send calls to machine \(machine)."
    case .executableUnavailable(let name): "The required tool is unavailable: \(name)."
    case .couldNotStart(let name, let reason): "Could not start \(name): \(reason)"
    case .timedOut(let name, let seconds): "\(name) exceeded its \(seconds)-second time limit."
    case .outputUnavailable: "Harmony could not create a temporary tool output file."
    case .inputFileUnavailable: "Harmony could not create a temporary file for a tool's input."
    case .appDataUnavailable: "The App's KwiftDB connection is unavailable."
    case .cancelled: "The HSR operation was cancelled."
    }
  }
}
#endif
