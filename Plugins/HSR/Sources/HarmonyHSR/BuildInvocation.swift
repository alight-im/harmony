/// The `alight` arguments of an operation and how long it may run.
public struct AlightBuildInvocation: Equatable, Sendable {
  /// Validated arguments passed directly to the host executable.
  public let arguments: [String]
  /// Maximum elapsed time allowed for this operation.
  public let timeoutSeconds: Int64

  /// Rejects unsupported outpost requests before starting any host process.
  public static func make(operation: String, request: HSRAlightBuildRequest) throws -> Self {
    switch operation {
    case "list":
      return Self(arguments: ["list"], timeoutSeconds: 60)
    case "build", "install":
      guard let app = request.app else { throw HSRToolError.missingArgument("app") }
      guard operation == "build" || request.additionalApps.isEmpty else {
        throw HSRToolError.unsupported(app: "Alight Build", operation: "install multiple apps")
      }
      let apps = [app] + request.additionalApps
      try validateTargets(apps, packages: [])
      var arguments = [operation] + (try apps.map(HSRToolName.checked))
      if let platform = request.platform {
        arguments += ["--platform", try HSRToolName.checked(platform)]
      }
      if request.release { arguments.append("--release") }
      if request.ipa { arguments.append("--ipa") }
      if let sign = request.sign { arguments += ["--sign", try plain(sign, "sign")] }
      if let profile = request.profile {
        arguments += ["--profile", try plain(profile, "profile")]
      }
      if request.adHoc { arguments.append("--ad-hoc") }
      if request.unsigned { arguments.append("--unsigned") }
      if let scratchPath = request.scratchPath {
        arguments += ["--scratch-path", try plain(scratchPath, "scratchPath")]
      }
      if let jobs = request.jobs { arguments += ["--jobs", String(jobs)] }
      if let outpost = request.outpost {
        // The CLI resolves an omitted platform against its catalog before submitting.
        guard operation == "build", request.platform == nil || request.platform == "ios" else {
          throw HSRToolError.unsupported(app: "ABS outpost", operation: "install or non-iOS build")
        }
        if let jobs = request.jobs, !(1...4).contains(jobs) {
          throw HSRToolError.missingArgument("jobs between 1 and 4")
        }
        if let host = outpost.host {
          try validateHost(host)
          arguments += ["--outpost", host]
        }
        if let runtime = outpost.runtime {
          guard runtime.utf8.count == 64,
            runtime.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
          else { throw HSRToolError.missingArgument("a lowercase runtime digest from this outpost") }
          arguments += ["--runtime", runtime]
        }
        if outpost.includeGraphEdits { arguments.append("--include-graph-edits") }
      }
      // A whole app from scratch can take most of an hour.
      return Self(arguments: arguments, timeoutSeconds: 3_600 * Int64(apps.count))
    default:
      throw HSRToolError.unsupported(app: "Alight Build", operation: operation)
    }
  }

  /// One named command for the whole test selection. No compiler flags or command strings.
  public static func test(_ request: HSRAlightTestRequest) throws -> Self {
    try validateTargets(request.apps, packages: request.packages)
    guard (1...4).contains(request.jobs) else {
      throw HSRToolError.missingArgument("jobs between 1 and 4")
    }
    guard request.filter.utf8.count <= 1024 else { throw HSRToolError.missingArgument("a focused test filter") }
    let names = request.filter.split(separator: "|", omittingEmptySubsequences: false)
    guard (1...32).contains(names.count), names.allSatisfy({ name in
      let parts = name.split(separator: "/", omittingEmptySubsequences: false)
      return name.utf8.count <= 255 && (1...2).contains(parts.count) && parts.allSatisfy { identifier in
        guard let first = identifier.utf8.first, !(48...57).contains(first) else { return false }
        return identifier.utf8.allSatisfy {
          (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }
      }
    }) else { throw HSRToolError.missingArgument("a suite, test or Suite/method, separated by |") }
    var arguments = ["test"] + (try request.apps.map(HSRToolName.checked))
    for package in request.packages {
      guard package.utf8.count <= 4096,
        package.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ part in
          !part.isEmpty && part.first != "." && part.first != "-" && !part.contains("\\")
        }) else { throw HSRToolError.pathOutsideWork(package) }
      arguments += ["--package", try plain(package, "package")]
    }
    if let platform = request.platform {
      guard !request.apps.isEmpty else { throw HSRToolError.missingArgument("an app for platform") }
      arguments += ["--platform", try HSRToolName.checked(platform)]
    }
    arguments += ["--filter", request.filter]
    if let host = request.outpost {
      try validateHost(host)
      arguments += ["--outpost", host]
    }
    arguments += ["--jobs", String(request.jobs)]
    if request.includeGraphEdits { arguments.append("--include-graph-edits") }
    return Self(arguments: arguments, timeoutSeconds: 3_600 * Int64(request.apps.count + request.packages.count))
  }

  private static func validateTargets(_ apps: [String], packages: [String]) throws {
    guard (1...32).contains(apps.count + packages.count),
      Set(apps).count == apps.count, Set(packages).count == packages.count
    else { throw HSRToolError.missingArgument("one to 32 distinct targets") }
  }

  private static func validateHost(_ host: String) throws {
    guard host.hasSuffix(".mesh"), host.utf8.count <= 253,
      host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
        (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
          && label.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45
          }
      })
    else { throw HSRToolError.missingArgument("a lowercase .mesh outpost name") }
  }

  /// `value` when it cannot be read as an option.
  private static func plain(_ value: String, _ name: String) throws -> String {
    guard !value.isEmpty, !value.hasPrefix("-"), !value.utf8.contains(0) else {
      throw HSRToolError.missingArgument(name)
    }
    return value
  }
}
