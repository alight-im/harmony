#if os(macOS)
  import ServiceManagement

  /// Opens System Settings > Login Items, where macOS asks the person to
  /// allow the tunnel's agent.
  enum SMAppServiceSettings {
    static func open() {
      SMAppService.openSystemSettingsLoginItems()
    }
  }
#endif
