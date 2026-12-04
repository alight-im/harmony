import Foundation

/// One file of the package scripts are compiled against, as it was when this
/// program was built. The program carries them all, so it prepares scripts on
/// any computer, with no copy of Harmony's sources
/// (PLUGIN_ARCHITECTURE.md, Loading modules).
public struct HSRScriptPackageFile: Sendable {
  /// The module the file belongs to: `HarmonyHSR`, `Kten`, `KtenCore` or
  /// `HSRICUData`.
  public let module: String
  /// Where the file is in its module's folder.
  public let path: String
  let text: StaticString

  /// The file's bytes.
  public var contents: Data { text.withUTF8Buffer { Data($0) } }

  /// Every file of the package: the script SDK's, Kten's and ICU's reduced
  /// data. `HSRScriptPackageGenerator` writes the list when this target
  /// is built.
  public static var all: [HSRScriptPackageFile] { generated }
}
