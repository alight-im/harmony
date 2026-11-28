import KwiftDB

/// Every Harmony query and mutation, given to both the server's `SyncServer`
/// and each app's `Replica` (docs/DATA.md).
public enum HarmonyFunctions {
  /// The shared function registry.
  public static func make() throws -> Functions {
    try Functions(
      queries: HarmonyQueries.all,
      mutations: [
        ProjectMutations.save,
        ProjectMutations.delete,
        ConversationMutations.save,
        ConversationMutations.delete,
        ConversationMutations.read,
        ConversationMutations.dismissFailure,
        ConversationUpgradeMutations.upgrade,
        SendMutations.send,
        SendMutations.stop,
        RetitleMutations.request,
        SendMutations.steer,
        PreferencesMutations.save,
        ArtifactMutations.save,
        ArtifactMutations.delete,
        AppDataMutations.save,
        AppDataMutations.delete,
        PageMutations.save,
        PageMutations.delete,
        PluginHookMutations.save,
        PluginHookMutations.delete,
        PluginRunMutations.schedule,
        PluginRunMutations.cancel,
        WorkFolderMutations.save,
        WorkFolderMutations.delete,
        MemoryMutations.saveDocument,
        MemoryMutations.delete,
        MemoryMutations.savePage,
        MemoryMutations.deletePage,
        LibrarianAskMutations.ask,
        DeviceLogMutations.save,
        ModelLoginMutations.start,
        ModelLoginMutations.key,
        ModelLoginMutations.finish,
        ModelLoginMutations.delete,
        ModelLoginMutations.order,
        TunnelMutations.saveDevice,
        TunnelMutations.deleteDevice,
        TunnelMutations.seen,
        TunnelMutations.claimCall,
        TunnelMutations.finishCall,
        TunnelMutations.relay,
        TunnelMutations.progress,
        TunnelMutations.stopJob,
        AccountMutations.entitlement,
        AccountMutations.enforce,
        AccountMutations.plan,
        AppMutations.add,
        AppMutations.enable,
        AppMutations.current,
        AppMutations.remove,
        ReviewMutations.saveSettings,
        ReviewMutations.request,
        RecordingMutations.start,
        RecordingMutations.stop,
      ]
    )
  }
}
