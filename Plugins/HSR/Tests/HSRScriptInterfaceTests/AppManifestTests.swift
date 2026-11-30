import Foundation
import HSRAppManifest
import Klist
import Testing

/// An App folder's `App.klist`, read with the klist reader
/// (PLUGIN_ARCHITECTURE.md, Writing App.klist).
@Suite("App manifest")
struct AppManifestTests {
  @Test("a manifest's keys, nested dicts, arrays and booleans; absent keys are nil")
  func readsAManifest() throws {
    let klist = """
      <?xml version="1.0" encoding="UTF-8"?>
      <klist version="1">
      <dict>
          <string key="Identifier">cairn</string>
          <string key="Name">Cairn</string>
          <string key="Summary">Control Cairn &amp; its requests</string>
          <string key="Description">Description.md</string>
          <string key="Module">HSRCairn</string>
          <true key="HarmonyRelease"/>
          <array key="CoreTools">
              <string>HSRCairn.status</string>
              <string>HSRCairn.push</string>
          </array>
          <array key="HostTools">
              <string>cairn</string>
          </array>
          <dict key="VersionControl">
              <string key="System">cairn</string>
              <string key="Name">Cairn</string>
          </dict>
          <!-- the plugin's build product -->
          <string key="Plugin">CairnHSR.wasm</string>
          <number key="Ignored">0x10</number>
      </dict>
      </klist>
      """
    let folder = URL.temporaryDirectory.appending(path: "app-manifest-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItem(at: folder) } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    try Data(klist.utf8).write(to: folder.appending(path: HSRAppManifest.fileName))
    let manifest = try HSRAppManifest(folder: folder)
    #expect(manifest.identifier == "cairn")
    #expect(manifest.summary == "Control Cairn & its requests")
    #expect(manifest.harmonyRelease == true)
    #expect(manifest.version == nil)
    #expect(manifest.coreTools == ["HSRCairn.status", "HSRCairn.push"])
    #expect(manifest.hostTools == ["cairn"])
    #expect(manifest.versionControl == .init(system: "cairn", name: "Cairn"))
    #expect(manifest.moduleFiles == ["CairnHSR.wasm"])
  }

  @Test("a value in a dict without a key is refused")
  func refusesAKeylessValue() {
    let klist = #"<klist version="1"><dict><string>loose</string></dict></klist>"#
    #expect(throws: KlistError.self) { try Klist.dictionary(data: Data(klist.utf8)) }
  }
}
