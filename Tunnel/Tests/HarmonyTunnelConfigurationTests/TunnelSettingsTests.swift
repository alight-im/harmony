import Foundation
import HarmonyTunnelConfiguration
import Testing

/// A standalone tunnel's settings file: what is saved reads back, only the
/// person's account can read it, and a computer without one has none.
struct TunnelSettingsTests {
  let folder = FileManager.default.temporaryDirectory
    .appending(path: "tunnel-settings-\(UUID().uuidString)", directoryHint: .isDirectory)

  @Test func savedSettingsReadBackAndAreOwnerOnly() throws {
    defer { remove(folder) }
    let file = folder.appending(path: "Harmony/tunnel.kten")
    let settings = TunnelSettings(
      device: UUID().uuidString.lowercased(), account: "account-1", host: "sync.example.com", port: 4433,
      trustRoots: nil)
    try settings.save(to: file)
    #expect(try TunnelSettings.stored(in: file) == settings)
    #if !os(Windows)
      let mode = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.posixPermissions]
      #expect((mode as? NSNumber)?.intValue == 0o600)
    #endif
    try TunnelSettings.remove(at: file)
    #expect(try TunnelSettings.stored(in: file) == nil)
  }

  @Test func noFileIsNoStandaloneTunnel() throws {
    #expect(try TunnelSettings.stored(in: folder.appending(path: "missing.kten")) == nil)
  }

  private func remove(_ url: URL) {
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      Issue.record("could not remove \(url.path): \(error)")
    }
  }
}
