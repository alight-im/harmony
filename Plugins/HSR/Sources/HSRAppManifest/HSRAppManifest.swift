import Foundation
import Klist

/// An App folder's `App.klist`: what its publisher writes once about the App
/// (PLUGIN_ARCHITECTURE.md, Writing App.klist). `hsr-package <App folder>`
/// packages the folder from it. A package never says who publishes it: the
/// server sets the publisher from the publishing account.
public struct HSRAppManifest: Decodable, Sendable, Equatable {
  /// The App id: letters, digits, `-`, `_`, `.`.
  public var identifier: String
  public var name: String
  /// One line saying what it does.
  public var summary: String
  /// Optional topic for the Apps directory. Harmony can infer a topic from capabilities.
  public var category: String?
  /// The file, next to `App.klist`, holding its description (Markdown).
  public var description: String
  /// The file of its square PNG icon, 256 px or more.
  public var icon: String?
  /// Its script module, such as `HSRCairn`; its declared script API is the
  /// folder of that name in the App folder.
  public var module: String?
  /// Its version, `year.month.day[.patch]`; nil for one of Harmony's own
  /// Apps (``harmonyRelease``), which takes Harmony's release version.
  public var version: String?
  /// Whether it is one of Harmony's own Apps, versioned with Harmony.
  public var harmonyRelease: Bool?
  /// The file of its skill (Markdown): the first paragraph is the Work
  /// prompt's line about it, the rest is given once a function is loaded.
  public var skill: String?
  /// The functions the Work prompt lists for it, at most 10.
  public var coreTools: [String]?
  /// The executables its plugin runs as host processes, such as `kcode`:
  /// each computer reports which it has, and the Work prompt, the App page,
  /// `HSR.app(id).hostTools()` and `harmony app tools` show the missing ones
  /// (PLUGIN_ARCHITECTURE.md, Required host tools).
  public var hostTools: [String]?
  /// The version control system whose code review adapter its plugin is.
  public var versionControl: VersionControl?
  /// Its modules' files: looked for in the App folder, then in the folder
  /// its build put them in.
  public var plugin: String?
  public var helper: String?
  public var phoneUI: String?
  public var desktopUI: String?
  /// One-line summaries of its tool groups by name, replacing what the
  /// groups' doc comments say.
  public var toolGroups: [String: String]?
  /// Whether it is internal: `hsr-package build-apps` builds it only when
  /// named.
  public var `internal`: Bool?

  /// A version control system an App's plugin adapts for code review.
  public struct VersionControl: Decodable, Sendable, Equatable {
    public var system: String
    public var name: String

    public init(system: String, name: String) {
      self.system = system
      self.name = name
    }

    enum CodingKeys: String, CodingKey {
      case system = "System"
      case name = "Name"
    }
  }

  enum CodingKeys: String, CodingKey {
    case identifier = "Identifier"
    case name = "Name"
    case summary = "Summary"
    case category = "Category"
    case description = "Description"
    case icon = "Icon"
    case module = "Module"
    case version = "Version"
    case harmonyRelease = "HarmonyRelease"
    case skill = "Skill"
    case coreTools = "CoreTools"
    case hostTools = "HostTools"
    case versionControl = "VersionControl"
    case plugin = "Plugin"
    case helper = "Helper"
    case phoneUI = "PhoneUI"
    case desktopUI = "DesktopUI"
    case toolGroups = "ToolGroups"
    case `internal` = "Internal"
  }

  /// The file name of an App folder's manifest.
  public static let fileName = "App.klist"

  /// The manifest of the App folder `folder`.
  ///
  /// - Throws: `KlistError` or a `DecodingError` naming what is wrong.
  public init(folder: URL) throws {
    let file = folder.appending(path: Self.fileName)
    self = try KlistDecoder().decode(Self.self, from: Data(contentsOf: file), source: file.path(percentEncoded: false))
  }

  /// The module files its build must produce: plugin, Helper and UIs.
  public var moduleFiles: [String] { [plugin, helper, phoneUI, desktopUI].compactMap { $0 } }
}
