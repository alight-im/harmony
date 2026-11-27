import KwiftDB

extension PluginHookRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PluginHookRecord
    public var owner: String
    public var app: String
    public var hook: String
    public init(owner: String, app: String, hook: String) {
      self.owner = owner
      self.app = app
      self.hook = hook
    }
    public var values: [Value] { [.text(owner), .text(app), .text(hook)] }
  }
  public static var table: HarmonyTable { .pluginHooks }
  public var key: Key { Key(owner: owner, app: app, hook: hook) }
}

extension TimerRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = TimerRecord
    public var owner: String
    public var timer: String
    public init(owner: String, timer: String) { self.owner = owner; self.timer = timer }
    public var values: [Value] { [.text(owner), .text(timer)] }
  }
  public static var table: HarmonyTable { .timers }
  public var key: Key { Key(owner: owner, timer: timer) }
}

extension ScheduledRunRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ScheduledRunRecord
    public var owner: String
    public var run: String
    public init(owner: String, run: String) { self.owner = owner; self.run = run }
    public var values: [Value] { [.text(owner), .text(run)] }
  }
  public static var table: HarmonyTable { .scheduledRuns }
  public var key: Key { Key(owner: owner, run: run) }
}
