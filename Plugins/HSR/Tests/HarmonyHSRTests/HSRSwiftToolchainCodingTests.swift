import Foundation
import HarmonyHSR
import Testing

@Suite("Swift toolchain coding")
struct HSRSwiftToolchainCodingTests {
  @Test("toolchains use the generated union's keyed representation")
  func generatedUnionRepresentation() throws {
    let cases: [(HSRSwiftToolchain, [String: String])] = [
      (.swiftly("6.4.2"), ["swiftly": "6.4.2"]),
      (.xcode("26.1"), ["xcode": "26.1"]),
    ]
    for (toolchain, expected) in cases {
      let data = try JSONEncoder().encode(toolchain)
      #expect(try JSONDecoder().decode([String: String].self, from: data) == expected)
      #expect(try JSONDecoder().decode(HSRSwiftToolchain.self, from: JSONEncoder().encode(expected)) == toolchain)
    }
  }

  @Test("SDK listing uses the selected Xcode")
  func selectedXcodeSDKs() throws {
    let toolchains = HSRSwiftToolchains { executable, arguments, environment in
      switch (executable, arguments) {
      case ("which", _):
        return HSRCommandResult(exitCode: 0, output: "")
      case ("mdfind", _):
        return HSRCommandResult(exitCode: 0, output: "Example.app\n")
      case ("defaults", ["read", "Example.app/Contents/Info", "CFBundleShortVersionString"]):
        return HSRCommandResult(exitCode: 0, output: "26.1\n")
      case ("defaults", ["read", "Example.app/Contents/Info", "CFBundleVersion"]):
        return HSRCommandResult(exitCode: 0, output: "test\n")
      case ("xcrun", ["swift", "sdk", "list"]):
        return HSRCommandResult(exitCode: 0, output: "swift-sdk\n")
      case ("ls", ["-1", "Example.app/Contents/Developer"]):
        return HSRCommandResult(exitCode: 0, output: "Platforms\n")
      case ("ls", ["-1", "Example.app/Contents/Developer/Platforms"]):
        return HSRCommandResult(exitCode: 0, output: "MacOSX.platform\n")
      case ("ls", ["-1", "Example.app/Contents/Developer/Platforms/MacOSX.platform/Developer"]):
        return HSRCommandResult(exitCode: 0, output: "SDKs\n")
      case ("ls", ["-1", "Example.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs"]):
        return HSRCommandResult(exitCode: 0, output: "MacOSX26.1.sdk\n")
      default:
        return HSRCommandResult(exitCode: 1, output: "Unexpected command: \(executable) \(arguments)")
      }
    }
    let sdks = try toolchains.sdks(toolchain: .xcode("26.1"))
    #expect(sdks.map(\.name) == ["swift-sdk", "macosx26.1"])
  }
}
