/// Something a plan allows (docs/DATA.md, Accounts: Entitlements).
///
/// Names are written in full (`com.harmony.ai.web_search`); a short name
/// (`web_search`) reads as the full one.
public enum Entitlement: String, CaseIterable, Codable, Sendable, Identifiable {
  case memory = "com.harmony.ai.memory"
  case webSearch = "com.harmony.ai.web_search"
  case artifacts = "com.harmony.ai.artifacts"
  case fileAttachments = "com.harmony.ai.file_attachments"
  case voiceInput = "com.harmony.ai.voice_input"
  /// Images the person sends are shown to the model.
  case imageInput = "com.harmony.ai.image_input"
  case workMode = "com.harmony.ai.work_mode"
  case machineTunnel = "com.harmony.ai.machine_tunnel"
  case cloudVM = "com.harmony.ai.cloud_vm"
  case imageGeneration = "com.harmony.ai.image_generation"
  /// Being signed in to several accounts in the apps at once.
  case multiAccounts = "com.harmony.ai.multi_accounts"
  /// Choosing the models for background work.
  case backgroundModels = "com.harmony.ai.background_models"
  /// Mining past conversations for memories, in bulk.
  case memoryBackfill = "com.harmony.ai.memory_backfill"
  /// The apps' developer settings.
  case developerTools = "com.harmony.ai.developer_tools"
  /// Shortcuts to the developer page outside Settings.
  case developerUI = "com.harmony.ai.developer_ui_available"
  /// Experimental bash mode: shell commands on a Work conversation's chosen
  /// computer, through its tunnel (BASH_MODE.md).
  case hostMachine = "com.harmony.ai.host_machine"
  /// Recording model requests out as Markdown on the server (Context export).
  case contextExport = "com.harmony.ai.context_export"
  /// Models priced at zero.
  case freeModels = "com.harmony.ai.models.free"
  /// Models up to Claude Haiku's price.
  case cheapModels = "com.harmony.ai.models.cheap"
  /// Models up to Claude Sonnet's price.
  case mediumModels = "com.harmony.ai.models.medium"
  /// Models up to Claude Opus's price.
  case highModels = "com.harmony.ai.models.high"
  /// Models dearer than Claude Opus.
  case premiumModels = "com.harmony.ai.models.premium"
  /// The Chat Bot: one persistent conversation that also checks in on its
  /// own every hour.
  case bot = "com.harmony.ai.bot"
  /// The Bot's own browser in the cloud.
  case botBrowser = "com.harmony.ai.bot_browser"
  /// Model servers of the person's own, reached through their computer.
  case customEndpoints = "com.harmony.ai.custom_endpoints"

  /// The prefix every full name starts with.
  public static let prefix = "com.harmony.ai."

  public var id: String { rawValue }

  /// The entitlement `name` names, full or short; nil for an unknown one.
  public init?(name: String) {
    self.init(rawValue: name.hasPrefix(Self.prefix) ? name : Self.prefix + name)
  }

  /// The name without the prefix (`web_search`).
  public var shortName: String { String(rawValue.dropFirst(Self.prefix.count)) }

  /// What the apps call it.
  public var title: String {
    switch self {
    case .memory: "Memory"
    case .webSearch: "Web search"
    case .artifacts: "Artifacts"
    case .fileAttachments: "File attachments"
    case .voiceInput: "Voice input"
    case .imageInput: "Image input"
    case .workMode: "Work mode"
    case .machineTunnel: "Computer tunnel"
    case .cloudVM: "Cloud computer"
    case .imageGeneration: "Image generation"
    case .multiAccounts: "Multiple accounts"
    case .backgroundModels: "Background models"
    case .memoryBackfill: "Memory backfill"
    case .developerTools: "Developer tools"
    case .developerUI: "Developer shortcuts"
    case .hostMachine: "Bash mode"
    case .contextExport: "Context export"
    case .freeModels: "Free models"
    case .cheapModels: "Cheap models"
    case .mediumModels: "Medium models"
    case .highModels: "High models"
    case .premiumModels: "Premium models"
    case .bot: "Bot"
    case .botBrowser: "Bot browser"
    case .customEndpoints: "Custom endpoints"
    }
  }
}
