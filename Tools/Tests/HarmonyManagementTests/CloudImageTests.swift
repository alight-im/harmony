import Foundation
import HarmonyManagement
import Testing

/// The harmony-cloud image is assembled from pinned inputs: a base image and
/// one deterministic layer (docs/apps CLI, Cloud; Infrastructure: Containers).
@Suite("Cloud image")
struct CloudImageTests {
  static let files = [
    ImageLayerFile(path: "/usr/local/bin/harmony", contents: Data("harmony".utf8), mode: 0o755),
    ImageLayerFile(path: "/usr/local/bin/harmony-tunnel", contents: Data(repeating: 7, count: 700), mode: 0o755),
  ]

  /// The entries of a ustar archive: name, mode and size, in order.
  static func entries(_ archive: Data) -> [(name: String, mode: Int, size: Int)] {
    var entries: [(String, Int, Int)] = []
    var offset = 0
    let bytes = [UInt8](archive)
    func text(_ range: Range<Int>) -> String {
      String(decoding: bytes[range].prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
    while offset + 512 <= bytes.count, bytes[offset] != 0 {
      let prefix = text(offset + 345..<offset + 500)
      let name = text(offset..<offset + 100)
      let size = Int(text(offset + 124..<offset + 136), radix: 8) ?? 0
      entries.append(((prefix.isEmpty ? "" : prefix + "/") + name, Int(text(offset + 100..<offset + 108), radix: 8) ?? 0, size))
      offset += 512 + (size + 511) / 512 * 512
    }
    return entries
  }

  static func base() throws -> (manifest: Data, config: Data) {
    let config = try JSONSerialization.data(withJSONObject: [
      "architecture": "arm64", "os": "linux",
      "config": ["Env": ["PATH=/usr/bin:/bin", "HOME=/root"], "Cmd": ["bash"]],
      "rootfs": ["type": "layers", "diff_ids": ["sha256:" + String(repeating: "a", count: 64)]],
    ])
    let manifest = try JSONSerialization.data(withJSONObject: [
      "schemaVersion": 2, "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "config": ["mediaType": "application/vnd.oci.image.config.v1+json", "digest": "sha256:" + String(repeating: "b", count: 64), "size": 1],
      "layers": [["mediaType": "application/vnd.oci.image.layer.v1.tar", "digest": "sha256:" + String(repeating: "c", count: 64), "size": 1]],
    ])
    return (manifest, config)
  }

  @Test("a layer holds the files and their folders, and the same files give the same digest")
  func layer() throws {
    let layer = try ImageLayer(files: Self.files)
    let entries = Self.entries(layer.bytes)
    #expect(entries.map(\.name) == ["usr/", "usr/local/", "usr/local/bin/", "usr/local/bin/harmony", "usr/local/bin/harmony-tunnel"])
    #expect(entries.last?.size == 700)
    #expect(entries.last?.mode == 0o755)
    #expect(try ImageLayer(files: Self.files.reversed()).digest == layer.digest)
    #expect(try ImageLayer(files: [Self.files[0]]).digest != layer.digest)
  }

  @Test("the image runs harmony cloud serve with its home under /data, over the base's layers")
  func assembly() throws {
    let (manifest, config) = try Self.base()
    let layer = try ImageLayer(files: Self.files)
    let image = try CloudImageAssembly(baseManifest: manifest, baseConfig: config, layer: layer, toolchain: "6.4.2")
    let built = try #require(try JSONSerialization.jsonObject(with: image.config) as? [String: Any])
    let settings = try #require(built["config"] as? [String: Any])
    #expect((settings["Entrypoint"] as? [String])?.suffix(2) == ["cloud", "serve"])
    let environment = settings["Env"] as? [String] ?? []
    #expect(environment.contains { $0.hasPrefix("HOME=/data/") })
    #expect(environment.contains("HARMONY_SWIFT_TOOLCHAIN=6.4.2"))
    #expect(environment.filter { $0.hasPrefix("HOME=") }.count == 1)
    #expect((built["rootfs"] as? [String: Any])?["diff_ids"] as? [String] == ["sha256:" + String(repeating: "a", count: 64), layer.digest])
    let pushed = try #require(try JSONSerialization.jsonObject(with: image.manifest) as? [String: Any])
    let layers = (pushed["layers"] as? [[String: Any]])?.compactMap { $0["digest"] as? String }
    #expect(layers == ["sha256:" + String(repeating: "c", count: 64), layer.digest])
    #expect((pushed["config"] as? [String: Any])?["digest"] as? String != nil)
  }

  @Test("a base for another platform, or an input not pinned, is refused")
  func refusals() throws {
    let wrong = try JSONSerialization.data(withJSONObject: ["architecture": "amd64", "os": "linux"])
    #expect(throws: CloudImageError.wrongPlatform) {
      try CloudImageAssembly(baseManifest: try Self.base().manifest, baseConfig: wrong, layer: try ImageLayer(files: []), toolchain: "6.4.2")
    }
    #expect(throws: CloudImageError.self) { try PinnedImage("docker.io/library/swift:latest") }
    #expect(throws: CloudImageInputError.self) { try CloudImageInput("/usr/local/bin/cairn=https://example.com/cairn") }
    #expect(try CloudImageInput("/usr/local/bin/cairn=/tmp/cairn").sha256 == nil)
  }
}
