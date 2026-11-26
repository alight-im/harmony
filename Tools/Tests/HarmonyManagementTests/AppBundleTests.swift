import Foundation
import HarmonyManagement
import Testing

@Suite("App bundle")
struct AppBundleTests {
  private let info = InfoPlist(
    bundleIdentifier: "ai.example.Harmony",
    name: "Harmony",
    executable: "Harmony",
    version: "2.3",
    build: "45",
    minimumSystemVersion: "15.0"
  )

  /// A tiny stand-in for a built product.
  private func fixtureExecutable(in directory: URL) throws -> URL {
    let url = directory.appending(path: "Harmony")
    try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
    return url
  }

  @Test func infoPlistHasTheTypedValues() throws {
    let plist = try #require(
      try PropertyListSerialization.propertyList(from: info.xmlData(), format: nil) as? [String: Any])
    #expect(plist["CFBundleIdentifier"] as? String == "ai.example.Harmony")
    #expect(plist["CFBundleName"] as? String == "Harmony")
    #expect(plist["CFBundleDisplayName"] as? String == "Harmony")
    #expect(plist["CFBundleExecutable"] as? String == "Harmony")
    #expect(plist["CFBundlePackageType"] as? String == "APPL")
    #expect(plist["CFBundleShortVersionString"] as? String == "2.3")
    #expect(plist["CFBundleVersion"] as? String == "45")
    #expect(plist["LSMinimumSystemVersion"] as? String == "15.0")
    #expect(plist["NSPrincipalClass"] as? String == "NSApplication")
    #expect(plist["NSHighResolutionCapable"] as? Bool == true)
  }

  @Test func infoPlistIsXML() throws {
    let text = String(decoding: try info.xmlData(), as: UTF8.self)
    #expect(text.contains("<?xml"))
    #expect(text.contains("<key>CFBundleIdentifier</key>"))
  }

  @Test func assemblesTheBundleLayout() async throws {
    try await withTemporaryDirectory { directory in
      let executable = try fixtureExecutable(in: directory)
      let resource = directory.appending(path: "Harmony_Harmony.bundle", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: resource, withIntermediateDirectories: true)
      try "x".write(to: resource.appending(path: "file.txt"), atomically: true, encoding: .utf8)

      let output = directory.appending(path: "out", directoryHint: .isDirectory)
      let bundle = try AppBundle(info: info).assemble(executable: executable, resources: [resource], in: output)

      #expect(bundle.lastPathComponent == "Harmony.app")
      let fileManager = FileManager.default
      #expect(fileManager.fileExists(atPath: bundle.appending(path: "Contents/Info.plist").path))
      #expect(fileManager.isExecutableFile(atPath: bundle.appending(path: "Contents/MacOS/Harmony").path))
      #expect(fileManager.fileExists(atPath: bundle.appending(path: "Contents/Resources/Harmony_Harmony.bundle/file.txt").path))
      let plist = try Data(contentsOf: bundle.appending(path: "Contents/Info.plist"))
      #expect(try PropertyListSerialization.propertyList(from: plist, format: nil) is [String: Any])
    }
  }

  @Test func bundlesHelpersAndLaunchAgents() async throws {
    try await withTemporaryDirectory { directory in
      let executable = try fixtureExecutable(in: directory)
      let helper = directory.appending(path: "harmony-tunnel", directoryHint: .notDirectory)
      try FileManager.default.copyItem(at: executable, to: helper)
      let agent = LaunchAgentPlist(
        label: "ai.sunday.harmony.tunnel", bundleProgram: "Contents/MacOS/harmony-tunnel",
        associatedBundleIdentifiers: ["ai.sunday.test"])
      let output = directory.appending(path: "out", directoryHint: .isDirectory)
      let bundle = try AppBundle(info: info).assemble(executable: executable, helpers: [helper], launchAgents: [agent], in: output)

      #expect(FileManager.default.isExecutableFile(atPath: bundle.appending(path: "Contents/MacOS/harmony-tunnel").path))
      let data = try Data(contentsOf: bundle.appending(path: "Contents/Library/LaunchAgents/ai.sunday.harmony.tunnel.plist"))
      let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
      #expect(plist["Label"] as? String == "ai.sunday.harmony.tunnel")
      #expect(plist["BundleProgram"] as? String == "Contents/MacOS/harmony-tunnel")
      #expect(plist["RunAtLoad"] as? Bool == true)
      #expect(plist["KeepAlive"] as? Bool == true)
      #expect(plist["AssociatedBundleIdentifiers"] as? [String] == ["ai.sunday.test"])
    }
  }

  @Test func reassemblingReplacesTheOldBundle() async throws {
    try await withTemporaryDirectory { directory in
      let executable = try fixtureExecutable(in: directory)
      let bundle = AppBundle(info: info)
      let first = try bundle.assemble(executable: executable, in: directory)
      try "stale".write(to: first.appending(path: "Contents/Resources/old.txt"), atomically: true, encoding: .utf8)
      let second = try bundle.assemble(executable: executable, in: directory)
      #expect(!FileManager.default.fileExists(atPath: second.appending(path: "Contents/Resources/old.txt").path))
    }
  }

  @Test func codesignCommandUsesIdentityOrAdHoc() {
    let bundle = URL(fileURLWithPath: "/tmp/Harmony.app")
    #expect(CodeSigner(identity: nil).command(signing: bundle).arguments == ["--force", "--deep", "--sign", "-", "/tmp/Harmony.app"])
    #expect(CodeSigner(identity: "").command(signing: bundle).arguments.contains("-"))
    #expect(CodeSigner(identity: "Developer ID X").command(signing: bundle).arguments.contains("Developer ID X"))
    let listed = [
      "  1) 0123456789ABCDEF0123456789ABCDEF01234567 \"Apple Development: someone (TEAM)\"",
      "  2) 89ABCDEF0123456789ABCDEF0123456789ABCDEF \"Apple Development: someone (TEAM)\"",
      "     2 valid identities found",
    ]
    #expect(CodeSigner.developmentIdentity(in: listed) == "0123456789ABCDEF0123456789ABCDEF01234567")
    #expect(CodeSigner.developmentIdentity(in: ["     0 valid identities found"]) == nil)
  }
}
