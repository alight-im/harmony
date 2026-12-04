import ArgumentParser
import Foundation
import HarmonyManagement

extension CloudCommand {
  /// `harmony cloud image`: builds the `harmony-cloud` template's image and
  /// pushes it to an ACS registry repository (docs/apps CLI, Cloud).
  struct Image: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "image",
      abstract: "Build the harmony-cloud image over a pinned base and push it to an ACS registry repository.",
      discussion: """
        Every file is pinned: the base by digest, each --add by SHA-256 (a download must name \
        one). The image needs harmony and harmony-tunnel built for linux/arm64 (swift build \
        --swift-sdk with the static Linux SDK, -c release), and swiftly, xtool and cairn. It \
        prints the digest to register (`POST v1/compute/images`, kind container) and publish as \
        the harmony-cloud template; it registers nothing itself. ACS_TOKEN is the ACS key used \
        to push.
        """
    )

    @Option(help: "The base image, <registry>/<repository>@sha256:<hex>, linux/arm64 with git.")
    var base: String

    @Option(help: "The ACS control plane, such as https://acs.alight.im.")
    var acs: String

    @Option(help: "The ACS registry repository id to push to.")
    var repository: String

    @Option(help: "The tag to push the manifest as.")
    var tag: String = "harmony-cloud"

    @Option(help: "The Swift toolchain version Harmony pins, which swiftly installs in the sandbox.")
    var toolchain: String

    @Option(name: .customLong("add"), help: "<path in image>=<file or https URL>#<sha256>; repeat for each file.")
    var inputs: [String] = []

    @Flag(help: "Assemble and check the image without pushing it.")
    var dryRun = false

    static let required = ["harmony", "harmony-tunnel", "swiftly", "xtool", "cairn"]

    func run() async throws {
      let added = try inputs.map(CloudImageInput.init)
      let names = Set(added.map { ($0.path as NSString).lastPathComponent })
      let missing = Self.required.filter { !names.contains($0) }
      guard missing.isEmpty else { throw ValidationError("add \(missing.joined(separator: ", ")) with --add") }
      var files: [ImageLayerFile] = []
      for input in added {
        let executable = Self.required.contains((input.path as NSString).lastPathComponent)
        files.append(ImageLayerFile(path: input.path, contents: try await input.contents(), mode: executable ? 0o755 : 0o644))
      }
      let pinned = try PinnedImage(base)
      let registry = CloudImageRegistry()
      let (manifest, config) = try await registry.base(pinned)
      let image = try CloudImageAssembly(
        baseManifest: manifest, baseConfig: config, layer: try ImageLayer(files: files), toolchain: toolchain)
      Console.standard("assembled \(image.digest) (layer \(image.layer.digest), \(image.layer.bytes.count) bytes)")
      guard !dryRun else { return }
      guard let token = ProcessInfo.processInfo.environment["ACS_TOKEN"], !token.isEmpty else {
        throw ValidationError("set ACS_TOKEN to an ACS key that may push to the repository")
      }
      guard let endpoint = URL(string: acs) else { throw ValidationError("\(acs) is not a URL") }
      try await registry.push(image, base: pinned, to: repository, tag: tag, acs: endpoint, token: token)
      Console.standard("pushed \(repository):\(tag) = \(image.digest)")
    }
  }
}
