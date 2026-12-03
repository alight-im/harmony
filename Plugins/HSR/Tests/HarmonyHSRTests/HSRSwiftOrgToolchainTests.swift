import Foundation
import HarmonyHSR
import Testing

/// Finding swift.org's toolchain installed beside Xcode, which is on no
/// `PATH`: the tunnel's `--prepare-scripts` answered `swiftUnavailable` on a
/// Mac whose only Swift 6.4.2 release toolchain was installed that way.
@Suite("swift.org toolchain beside Xcode")
struct HSRSwiftOrgToolchainTests {
  private static let xcodeSwift = "/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift"
  private static let swiftOrgSwift = "/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin/swift"

  /// A host whose xcrun resolves the `swift` alias to `aliased`.
  private static func toolchains(xcrunInstalled: Bool = true, aliased: String) -> HSRSwiftToolchains {
    HSRSwiftToolchains { executable, arguments, _ in
      switch (executable, arguments) {
      case ("which", ["xcrun"]):
        return HSRCommandResult(exitCode: xcrunInstalled ? 0 : 1, output: "")
      case ("xcrun", ["--toolchain", "swift", "--find", "swift"]):
        return HSRCommandResult(exitCode: 0, output: aliased + "\n")
      case ("xcrun", ["--find", "swift"]):
        return HSRCommandResult(exitCode: 0, output: xcodeSwift + "\n")
      case ("xcrun", ["--toolchain", "swift", "swift", "--version"]):
        return HSRCommandResult(
          exitCode: 0, output: "Apple Swift version 6.4.2 (swift-6.4.2-RELEASE)\nTarget: arm64-apple-macosx27.2.0\n")
      default:
        return HSRCommandResult(exitCode: 1, output: "Unexpected command: \(executable) \(arguments)")
      }
    }
  }

  @Test("testSwiftOrgToolchainIsFoundThroughXcrun")
  func testSwiftOrgToolchainIsFoundThroughXcrun() throws {
    let found = try #require(try Self.toolchains(aliased: Self.swiftOrgSwift).swiftOrgSwift())
    #expect(found.executable == Self.swiftOrgSwift)
    #expect(found.version.contains("(swift-6.4.2-RELEASE)"))
  }

  @Test("testXcodesOwnSwiftIsNotTakenForOne")
  func testXcodesOwnSwiftIsNotTakenForOne() throws {
    #expect(try Self.toolchains(aliased: Self.xcodeSwift).swiftOrgSwift() == nil)
  }

  @Test("testNoXcrunMeansNone")
  func testNoXcrunMeansNone() throws {
    #expect(try Self.toolchains(xcrunInstalled: false, aliased: Self.swiftOrgSwift).swiftOrgSwift() == nil)
  }
}
