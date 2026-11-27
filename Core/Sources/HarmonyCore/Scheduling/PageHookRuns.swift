import KwiftDB

/// Adds the `page.updated` runs a page change sends, in the change's own
/// mutation (docs/PLUGIN_ARCHITECTURE.md, Hooks; docs/PAGES.md, Hooks on
/// pages).
enum PageHookRuns {
  /// Adds one run per hook of another App watching `page`, or folds the
  /// change into that hook's run for the page that has not been sent yet.
  static func add(
    owner: String, page: String, version: Int64, change: PageChange, by app: String?, at: Int64, rows: HarmonyRows
  ) async throws {
    // Runs are the server's: a replica that never synced these tables
    // leaves them to the server, which runs the same mutation again.
    guard try await rows.has(.pluginHooks), try await rows.has(.scheduledRuns) else { return }
    let hooks = try await rows.all(PluginHookRecord.self, where: [
      .equals("owner", owner), .equals("event", PluginHookEvent.pageUpdated),
    ])
    for hook in hooks where hook.app != app && (hook.page == nil || hook.page == page) {
      let waiting = try await rows.all(ScheduledRunRecord.self, where: [
        .equals("owner", owner), .equals("state", ScheduledRunRecord.State.queued),
        .equals("hook", hook.hook), .equals("app", hook.app), .equals("page", page),
      ])
      if var run = waiting.first {
        run.version = version
        run.change = change.rawValue
        run.updated = at
        try await rows.save(run)
        continue
      }
      try await rows.save(ScheduledRunRecord(
        owner: owner, run: "hook-\(hook.app)-\(hook.hook)-\(page)-\(version)", kind: .hook, app: hook.app,
        operation: hook.operation, hook: hook.hook, event: PluginHookEvent.pageUpdated.rawValue, page: page,
        version: version, change: change.rawValue, due: at, created: at, updated: at))
    }
  }
}
