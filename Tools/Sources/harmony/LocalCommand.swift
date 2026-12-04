import ArgumentParser
import HarmonyManagement

/// `harmony local …`: a harmonyd running on this computer, for testing
/// (production runs on ACS). What `harmony-server` did before `harmony`.
struct LocalCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "local",
    abstract: "A harmonyd on this computer, for testing.",
    discussion: "Never stop or restart it in the foreground from inside a harmonyd agent run.",
    subcommands: [Status.self, Start.self, Stop.self, Restart.self, Logs.self, Env.self],
    defaultSubcommand: Status.self
  )

  struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show what is running (the default).")

    func run() async throws {
      let tool = HarmonyTool()
      for line in try await tool.status().lines { tool.console(line) }
    }
  }

  struct Start: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Start harmonyd with the saved environment.")

    func run() async throws {
      try await HarmonyTool().supervisor.start()
    }
  }

  struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop harmonyd, waiting for runs in progress.")

    @Flag(help: "Kill harmonyd after a grace period instead of waiting for runs.")
    var force = false

    func run() async throws {
      try await HarmonyTool().supervisor.stop(force: force)
    }
  }

  struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop, then start harmonyd.")

    @Flag(help: "Kill harmonyd after a grace period instead of waiting for runs.")
    var force = false

    func run() async throws {
      try await HarmonyTool().supervisor.restart(force: force)
    }
  }

  struct Logs: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show harmonyd's log.")

    @Flag(name: .short, help: "Follow the log as it grows.")
    var follow = false

    @Option(name: .shortAndLong, help: "How many lines to show first.")
    var lines = 60

    func run() async throws {
      let tool = HarmonyTool()
      let log = LogReader(url: tool.directories.serverLog)
      for line in try log.tail(lines: lines) { tool.console(line) }
      guard follow else { return }
      for try await line in log.follow() { tool.console(line) }
    }
  }

  struct Env: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "List or change the variables the local harmonyd runs with.",
      subcommands: [List.self, Set.self, Unset.self],
      defaultSubcommand: List.self
    )

    struct List: AsyncParsableCommand {
      static let configuration = CommandConfiguration(abstract: "List the variables (the default).")

      func run() async throws {
        let tool = HarmonyTool()
        let saved = try tool.store.load().values
        for (key, value) in saved.sorted(by: { $0.key < $1.key }) {
          tool.console("\(key)=\(EnvironmentSettings.display(value, for: key))")
        }
        for setting in KnownSetting.all where saved[setting.key] == nil {
          tool.console("\(setting.key)=\(setting.defaultValue)  (default)")
        }
      }
    }

    struct Set: AsyncParsableCommand {
      static let configuration = CommandConfiguration(abstract: "Set a variable.")

      @Argument var key: String
      @Argument var value: String

      func run() async throws {
        let tool = HarmonyTool()
        try tool.store.set(key, to: value)
        tool.console("set \(key); restart to apply")
      }
    }

    struct Unset: AsyncParsableCommand {
      static let configuration = CommandConfiguration(abstract: "Remove a variable.")

      @Argument var key: String

      func run() async throws {
        let tool = HarmonyTool()
        try tool.store.unset(key)
        tool.console("unset \(key); restart to apply")
      }
    }
  }
}
