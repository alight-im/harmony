import KwiftDB

/// What removing an App from an account takes away: its `apps` row, its kept
/// versions, its hooks, the timers it made and its runs not sent yet
/// (PLUGIN_ARCHITECTURE.md, Delivery). A person removing an App
/// (`harmony-app-remove`) and the server withdrawing a built-in App that is
/// no longer published both go through it.
public enum AppRemoval {
  public static func remove(_ record: AppRecord, in rows: HarmonyRows) async throws {
    let owned: [Condition] = [.equals("owner", record.owner), .equals("app", record.app)]
    for version in try await rows.all(AppVersionRecord.self, where: owned) { try await rows.remove(version.key) }
    for hook in try await rows.all(PluginHookRecord.self, where: owned) { try await rows.remove(hook.key) }
    for timer in try await rows.all(TimerRecord.self, where: [
      .equals("owner", record.owner), .equals("createdBy", record.app),
    ]) {
      try await rows.remove(timer.key)
    }
    for run in try await rows.all(ScheduledRunRecord.self, where: owned + [.equals("state", ScheduledRunRecord.State.queued)]) {
      try await rows.remove(run.key)
    }
    try await rows.remove(record.key)
  }
}
