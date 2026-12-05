#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One App as sent and installed: the contents of `<AppName>.hsr`, a Kten
/// document (PLUGIN_ARCHITECTURE.md, The `.hsr` file).
///
/// Its own module, without the WebAssembly runtime, so the server and the
/// `harmony` CLI read `.hsr` files too.
public struct HSRAppPackage: Codable, Sendable, Equatable {
  /// The UI's WebAssembly modules by kind of device.
  public struct UserInterface: Codable, Sendable, Equatable {
    public var phone: Data?
    public var desktop: Data?

    public init(phone: Data? = nil, desktop: Data? = nil) {
      self.phone = phone
      self.desktop = desktop
    }
  }

  /// The ABI every module of an App speaks.
  public static let currentABIVersion = 1
  /// What a `.hsr` file's name ends with.
  public static let fileExtension = "hsr"
  /// The largest plugin or Helper module: the HSR runtime's limit.
  public static let maximumRuntimeModuleBytes = 64 * 1024 * 1024
  /// The largest UI module: the web view runs it, not the HSR runtime, so it
  /// has its own limit.
  public static let maximumUIModuleBytes = 128 * 1024 * 1024
  /// The largest icon.
  public static let maximumIconBytes = 512 * 1024

  public var id: String
  public var name: String
  public var version: String
  public var abiVersion: Int
  /// One line saying what the App does, shown under its name.
  public var summary: String
  /// A short, human-readable topic for browsing related Apps.
  public var category: String?
  /// An internal package cannot be listed in the shared catalog.
  public var isInternal: Bool?
  /// What the App does, a paragraph or more (Markdown).
  public var description: String
  /// When it was packaged, `202611291547` (UTC, to the minute): written by
  /// `hsr-package`, never by hand. A package never names its publisher: the
  /// server sets it from the publishing account (docs/DATA.md, Publishers),
  /// and the `developer` key older packages hold is ignored.
  public var build: String?
  /// A square PNG, 256 px or more, at most ``maximumIconBytes``.
  public var icon: Data?
  public var ui: UserInterface?
  public var plugin: Data?
  public var helper: Data?
  /// The plugin's skill (Markdown), given to a Work reply once one of its
  /// functions is loaded.
  public var skill: String?
  /// The script module its functions are called through, such as `HSRSwift`
  /// (`HSR` for the HSR App); nil when scripts reach it only by
  /// `HSR.app(id)`.
  public var module: String?
  /// The few functions an agent reaches for to do most of what the App is
  /// for, named as a script calls them; the Work prompt lists only these
  /// (PLUGIN_ARCHITECTURE.md, Tool discovery). At most ``maximumCoreTools``.
  public var coreTools: [String]?
  /// The executables its plugin runs as host processes, from `HostTools`
  /// (PLUGIN_ARCHITECTURE.md, Required host tools); nil when it needs none.
  public var hostTools: [String]?
  /// The version control system whose code review adapter the plugin is
  /// (docs/REVIEW.md, Adapters); nil for most Apps.
  public var versionControl: VersionControl?
  /// What scripts can call through the App's script module, as data
  /// (PLUGIN_ARCHITECTURE.md, Script interfaces): `hsr-package` extracts it
  /// from the App's declared script API, and each computer writes the
  /// module from it. Nil for an App without one, as every package made
  /// before interfaces existed: it then has no script module.
  public var scriptInterface: HSRScriptInterface?

  /// A version control system an App's plugin adapts for code review.
  public struct VersionControl: Codable, Sendable, Equatable {
    /// Its id: `cairn`, `github`, `git`.
    public var system: String
    /// The name people read: `Cairn`.
    public var name: String

    public init(system: String, name: String) {
      self.system = system
      self.name = name
    }
  }

  public static let maximumCoreTools = 10

  enum CodingKeys: String, CodingKey {
    case id, name, version, abiVersion, summary, category, isInternal, description, icon, ui, plugin, helper, skill, module, coreTools
    case hostTools
    case versionControl, scriptInterface, build
  }

  public init(
    id: String, name: String, version: String, abiVersion: Int = Self.currentABIVersion,
    summary: String, description: String, category: String? = nil, isInternal: Bool? = nil, build: String? = nil, icon: Data? = nil,
    ui: UserInterface? = nil, plugin: Data? = nil, helper: Data? = nil, skill: String? = nil,
    module: String? = nil, coreTools: [String]? = nil, hostTools: [String]? = nil,
    versionControl: VersionControl? = nil, scriptInterface: HSRScriptInterface? = nil
  ) {
    self.hostTools = hostTools
    self.scriptInterface = scriptInterface
    self.versionControl = versionControl
    self.module = module
    self.coreTools = coreTools
    self.id = id
    self.name = name
    self.version = version
    self.abiVersion = abiVersion
    self.summary = summary
    self.category = category
    self.isInternal = isInternal
    self.description = description
    self.build = build
    self.icon = icon
    self.ui = ui
    self.plugin = plugin
    self.helper = helper
    self.skill = skill
  }

  /// Whether `id` is a valid App id: letters, digits, `-`, `_` and `.`, and
  /// not `.` or `..`.
  public static func isValidID(_ id: String) -> Bool {
    !id.isEmpty && id != "." && id != ".." && id.utf8.allSatisfy {
      ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || ($0 >= 48 && $0 <= 57) || $0 == 45 || $0 == 95 || $0 == 46
    }
  }

  /// Checks what every `.hsr` file must hold.
  ///
  /// - Throws: ``HSRAppPackageError`` naming what is wrong.
  public func validate() throws {
    guard Self.isValidID(id) else { throw HSRAppPackageError.invalidID(id) }
    if let category {
      guard (1...40).contains(category.count), category.utf8.count <= 160,
        category.first?.isLetter == true, category.last?.isWhitespace == false,
        !category.contains("  "), category.allSatisfy({ $0.isLetter || $0.isNumber || " &-".contains($0) }),
        !["installed", "all apps"].contains(category.lowercased())
      else { throw HSRAppPackageError.invalidCategory(id) }
    }
    guard abiVersion == Self.currentABIVersion else { throw HSRAppPackageError.unsupportedABI(abiVersion) }
    if let icon, icon.count > Self.maximumIconBytes { throw HSRAppPackageError.moduleTooLarge(id, icon.count) }
    for tool in hostTools ?? [] where !Self.isValidHostTool(tool) {
      throw HSRAppPackageError.invalidHostTool(id, tool)
    }
    if let coreTools, coreTools.count > Self.maximumCoreTools {
      throw HSRAppPackageError.tooManyCoreTools(id, coreTools.count)
    }
    if let versionControl {
      guard Self.isValidID(versionControl.system), !versionControl.name.isEmpty, plugin != nil else {
        throw HSRAppPackageError.invalidVersionControl(id)
      }
    }
    if let scriptInterface {
      // The interface is the script module: it needs the module's name and
      // a plugin to answer its calls.
      guard scriptInterface.module == module, plugin != nil else {
        throw HSRAppPackageError.invalidScriptInterface(
          id, "it needs an HSR plugin and must name the package's module \(module ?? "(none)")")
      }
      do {
        try HSRScriptInterfaceRules.validate(scriptInterface)
      } catch {
        throw HSRAppPackageError.invalidScriptInterface(id, "\(error)")
      }
    }
    let runtime = [plugin, helper].compactMap { $0 }
    let interface = [ui?.phone, ui?.desktop].compactMap { $0 }
    // The HSR App carries only its skill: its functions are the runtime's.
    guard !runtime.isEmpty || !interface.isEmpty || skill != nil else { throw HSRAppPackageError.empty(id) }
    if let large = runtime.first(where: { $0.count > Self.maximumRuntimeModuleBytes }) {
      throw HSRAppPackageError.moduleTooLarge(id, large.count)
    }
    if let large = interface.first(where: { $0.count > Self.maximumUIModuleBytes }) {
      throw HSRAppPackageError.moduleTooLarge(id, large.count)
    }
  }

  /// Whether a host executable can be named in a process request.
  public static func isValidHostTool(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && name.utf8.allSatisfy {
      ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || $0 == 45 || $0 == 46 || $0 == 95
    }
  }
}

/// Why a `.hsr` file was refused.
public enum HSRAppPackageError: Error, Equatable, Sendable, LocalizedError {
  case invalidID(String)
  case invalidCategory(String)
  case unsupportedABI(Int)
  case empty(String)
  case moduleTooLarge(String, Int)
  case notInstalled(String)
  case componentMissing(String, String)
  case tooManyCoreTools(String, Int)
  case invalidHostTool(String, String)
  case invalidVersionControl(String)
  case invalidScriptInterface(String, String)

  public var errorDescription: String? {
    switch self {
    case .invalidCategory(let id): "Give \(id) a short category starting with a letter, or omit Category to use automatic grouping."
    case .invalidID(let id): "\(id) is not a valid App id."
    case .unsupportedABI(let version): "The App speaks ABI version \(version); Harmony speaks \(HSRAppPackage.currentABIVersion)."
    case .empty(let id): "\(id).hsr holds no UI, plugin, Helper or skill."
    case .moduleTooLarge(let id, let size): "A module in \(id).hsr is too large (\(size) bytes)."
    case .notInstalled(let id): "No installed .hsr file has App id \(id)."
    case .componentMissing(let id, let component): "App \(id) has no \(component)."
    case .invalidHostTool(let id, let tool):
      "App \(id) names host tool \"\(tool)\"; a host tool is an executable's bare name, such as `kcode`."
    case .tooManyCoreTools(let id, let count):
      "App \(id) names \(count) core tools; at most \(HSRAppPackage.maximumCoreTools)."
    case .invalidVersionControl(let id):
      "\(id)'s versionControl needs a system id, a name and an HSR plugin to adapt it."
    case .invalidScriptInterface(let id, let reason): "\(id)'s script interface is invalid: \(reason)"
    }
  }
}
