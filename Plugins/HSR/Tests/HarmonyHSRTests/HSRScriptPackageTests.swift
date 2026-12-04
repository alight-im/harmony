import Foundation
import HSRScriptPackage
import Testing

/// The package scripts are compiled against, as the program carries it.
@Suite("Script package")
struct HSRScriptPackageTests {
  /// Where each module's files are in the sources this test was built from.
  private static let folders: [String: URL] = {
    let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    return [
      "HarmonyHSR": package.appending(path: "Sources/HarmonyHSR"),
      "Kten": package.appending(path: "../../../../swift-packages/kten/Sources/Kten").standardizedFileURL,
      "KtenCore": package.appending(path: "../../../../swift-packages/kten/Sources/KtenCore").standardizedFileURL,
      "HSRICUData": package.appending(path: "ScriptSupport/HSRICUData"),
    ]
  }()

  @Test("every file is carried byte for byte")
  func carriesFilesUnchanged() throws {
    #expect(Set(HSRScriptPackageFile.all.map(\.module)) == Set(Self.folders.keys))
    for file in HSRScriptPackageFile.all {
      let folder = try #require(Self.folders[file.module])
      let source = try Data(contentsOf: folder.appending(path: file.path))
      #expect(file.contents == source, "\(file.module)/\(file.path)")
    }
  }

  @Test("the script SDK is every file that says it belongs to it, and no other")
  func carriesTheWholeSDK() throws {
    let folder = try #require(Self.folders["HarmonyHSR"])
    let marked = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "swift" }
      .filter { try String(contentsOf: $0, encoding: .utf8).hasPrefix("// HSR script SDK") }
      .map(\.lastPathComponent)
    let carried = HSRScriptPackageFile.all.filter { $0.module == "HarmonyHSR" }.map(\.path)
    #expect(carried.count > 1)
    #expect(Set(carried) == Set(marked))
  }
}
