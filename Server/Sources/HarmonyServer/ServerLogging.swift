import ACSConfiguration
import Foundation
import HarmonyWorker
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
/// It starts at `info`; the live config's `logging.level` and
/// `logging.subsystemLevels` set the levels from then on (`apply`). `debug`
/// also logs every sync message, not just slow ones.
enum ServerLogging {
  static func bootstrap(_ environment: [String: String]) {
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
      configuration.defaultMinimumLevel = .info
    }
    LoggingSystem.bootstrap(KwiftLogHandler.init)
    #log(.notice, "the process started", in: "harmony.server") {
      "pid" => Int(source.processID)
      "machine" => source.machine
    }
    if let spoolProblem {
      #log(.error, "the log spool could not be opened; crashes will not be recorded", in: "harmony.server") {
        "root" => LogSpool.root(environment: environment).path
        "error" => spoolProblem
      }
    }
  }

  /// Sets the levels `settings` names, from the next event on.
  static func apply(_ settings: ServerSettings) {
    let levels = settings.logLevels
    var subsystems: [LogSubsystem: KwiftLog.LogLevel] = [:]
    for (name, level) in levels.subsystems { subsystems[LogSubsystem(name)] = kwiftLog(level) }
    LogRuntime.configure { configuration in
      configuration.defaultMinimumLevel = kwiftLog(levels.level)
      configuration.subsystemMinimumLevels = subsystems
    }
    for entry in levels.ignored {
      #log(.warning, "a log level setting was ignored", in: "harmony.server") { "setting" => entry }
    }
  }

  private static func kwiftLog(_ level: ConfigLogLevel) -> KwiftLog.LogLevel {
    switch level {
    case .trace: .trace
    case .debug: .debug
    case .info: .info
    case .notice: .notice
    case .warning: .warning
    case .error: .error
    case .critical: .critical
    }
  }
}
