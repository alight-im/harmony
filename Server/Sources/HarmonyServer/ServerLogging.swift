import Foundation
import KwiftLog
import KwiftLogSwiftLog
import Logging

/// How `harmonyd` logs (docs: Logging): every event, whether from `#log` or
/// from a swift-log `Logger`, goes through KwiftLog to standard error, which
/// the guest's console keeps, and to the process's spool under
/// `KWIFTLOG_SPOOL`, written before anything can lose it. The crash handler
/// records a crash there, with the Swift runtime's fatal message, as the
/// process dies.
///
/// `HARMONY_LOG_LEVEL` sets the lowest level kept (default `info`; `debug`
/// also logs every sync message, not just slow ones), and
/// `HARMONY_LOG_LEVELS` sets it per subsystem
/// (`harmony.sync=debug,harmony.model=warning`).
enum ServerLogging {
  static func bootstrap(_ environment: [String: String]) {
    var problems: [String] = []
    let defaultLevel = level(environment["HARMONY_LOG_LEVEL"], problems: &problems) ?? .info
    var subsystems: [LogSubsystem: KwiftLog.LogLevel] = [:]
    for setting in (environment["HARMONY_LOG_LEVELS"] ?? "").split(separator: ",") {
      let parts = setting.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      if parts.count == 2, let named = level(parts[1], problems: &problems) {
        subsystems[LogSubsystem(parts[0])] = named
      } else {
        problems.append("HARMONY_LOG_LEVELS: \(setting)")
      }
    }
    var backends: [any LogBackend] = [TextLogBackend()]
    var spoolProblem: (any Error)?
    let source = LogSource(
      service: "harmonyd", release: environment["HARMONY_RELEASE"], region: environment["ACS_REGION"],
      machine: environment["KWIFTLOG_MACHINE"] ?? ProcessInfo.processInfo.hostName, instance: environment["ACS_INSTANCE_ID"])
    do {
      let spool = try LogSpool.open(source: source, environment: environment)
      try LogCrashHandler.install(spool: spool)
      backends.append(spool.backend)
    } catch {
      spoolProblem = error
    }
    LogRuntime.configure { configuration in
      configuration.backends = backends
      configuration.defaultMinimumLevel = defaultLevel
      configuration.subsystemMinimumLevels = subsystems
    }
    LoggingSystem.bootstrap(KwiftLogHandler.init)
    #log(.notice, "the process started", in: "harmony.server") {
      "pid" => Int(source.processID)
      "machine" => source.machine
    }
    for problem in problems {
      #log(.warning, "a log level setting was ignored", in: "harmony.server") { "setting" => problem }
    }
    if let spoolProblem {
      #log(.error, "the log spool could not be opened; crashes will not be recorded", in: "harmony.server") {
        "root" => LogSpool.root(environment: environment).path
        "error" => spoolProblem
      }
    }
  }

  /// The level `name` spells, or nil (noting the problem) when it spells
  /// none; nil without a problem when there is no setting.
  private static func level(_ name: String?, problems: inout [String]) -> KwiftLog.LogLevel? {
    guard let name else { return nil }
    if let level = KwiftLog.LogLevel.allCases.first(where: { $0.name == name.lowercased() }) { return level }
    problems.append("level \(name)")
    return nil
  }
}
