import Crypto
import Foundation

/// The `harmony-cloud` template's image: a digest-pinned base image with
/// Harmony's layer on top (Infrastructure: Sandbox, First customer: Harmony
/// Cloud). The base brings Linux, git and what swiftly needs; the layer
/// brings `harmony` (whose `harmony cloud serve` is the entry point), the
/// standalone `harmony-tunnel` with its resource bundles, swiftly, xtool and
/// Cairn's CLI. The configuration puts the home under the persistent `/data`,
/// so `~/.alight`, swiftly's toolchains and Cloud's folders survive restarts.
///
/// OCI manifests and configurations are JSON because the OCI image format
/// is; nothing of Harmony's own is.
public struct CloudImageAssembly: Sendable {
  public static let manifestType = "application/vnd.oci.image.manifest.v1+json"
  public static let configType = "application/vnd.oci.image.config.v1+json"
  /// Where the image's files go.
  public static let binaries = "/usr/local/bin"
  /// The home under `/data`, the only folder a sandbox keeps.
  public static let home = "/data/home"

  /// The image configuration, as JSON.
  public let config: Data
  /// The image manifest, as JSON.
  public let manifest: Data
  public let layer: ImageLayer

  /// The manifest's `sha256:` digest: what the image is pinned by.
  public var digest: String { Self.digest(manifest) }

  /// Puts `layer` over the base image whose manifest and configuration are
  /// given, and sets the entry point and environment.
  ///
  /// - Parameter toolchain: The Swift toolchain version Harmony pins, which
  ///   `harmony cloud serve` has swiftly install.
  public init(baseManifest: Data, baseConfig: Data, layer: ImageLayer, toolchain: String) throws {
    guard var manifest = try JSONSerialization.jsonObject(with: baseManifest) as? [String: Any],
      var config = try JSONSerialization.jsonObject(with: baseConfig) as? [String: Any],
      var layers = manifest["layers"] as? [[String: Any]]
    else { throw CloudImageError.unreadableBase }
    guard (config["architecture"] as? String) == "arm64", (config["os"] as? String) == "linux" else {
      throw CloudImageError.wrongPlatform
    }
    var settings = config["config"] as? [String: Any] ?? [:]
    var environment = (settings["Env"] as? [String] ?? []).filter {
      !$0.hasPrefix("HOME=") && !$0.hasPrefix("PATH=") && !$0.hasPrefix("HARMONY_SWIFT_TOOLCHAIN=")
    }
    let path = (settings["Env"] as? [String] ?? []).first { $0.hasPrefix("PATH=") }.map { String($0.dropFirst(5)) }
      ?? "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    environment += [
      "HOME=\(Self.home)",
      "PATH=\(Self.home)/.local/share/swiftly/bin:\(Self.binaries):\(path)",
      "HARMONY_SWIFT_TOOLCHAIN=\(toolchain)",
    ]
    settings["Env"] = environment
    settings["Entrypoint"] = ["\(Self.binaries)/harmony", "cloud", "serve"]
    settings["Cmd"] = NSNull()
    settings["WorkingDir"] = Self.home
    config["config"] = settings
    var rootfs = config["rootfs"] as? [String: Any] ?? ["type": "layers"]
    rootfs["diff_ids"] = (rootfs["diff_ids"] as? [String] ?? []) + [layer.digest]
    config["rootfs"] = rootfs
    config["created"] = "1970-01-01T00:00:00Z"
    config["history"] = (config["history"] as? [Any] ?? []) + [["created_by": "harmony cloud image"]]
    let configData = try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
    layers.append(["mediaType": ImageLayer.mediaType, "digest": layer.digest, "size": layer.bytes.count])
    manifest["schemaVersion"] = 2
    manifest["mediaType"] = Self.manifestType
    manifest["config"] = ["mediaType": Self.configType, "digest": Self.digest(configData), "size": configData.count]
    manifest["layers"] = layers
    self.config = configData
    self.manifest = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
    self.layer = layer
  }

  static func digest(_ data: Data) -> String {
    "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}

/// Why the Cloud image could not be made.
public enum CloudImageError: Error, CustomStringConvertible, Equatable {
  case unreadableBase
  case wrongPlatform
  case notPinned(String)
  case registry(String, Int)
  case mismatch(String)

  public var description: String {
    switch self {
    case .unreadableBase: "the base image's manifest or configuration does not read as an OCI image"
    case .wrongPlatform: "the base image is not linux/arm64, which ACS hosts run"
    case .notPinned(let reference): "\(reference) is not pinned by digest (registry/repository@sha256:…)"
    case .registry(let what, let status): "the registry refused \(what) (\(status))"
    case .mismatch(let what): "\(what) does not hash to its digest"
    }
  }
}
