import Foundation
import HarmonyHSR
import Testing

@Suite("Swift and Cargo toolchain operations")
struct HSRToolchainOperationTests {
  @Test("Swift build forwards the selected toolchain and Swift SDK")
  func swiftBuild() throws {
    var request = HSRSwift.Build()
    request.package = "source"
    request.product = "app"
    request.sdk = "x86_64-swift-linux-musl"
    request.toolchain = .swiftly("6.4.2")
    let operations = HSRSwiftToolsOperations { command, directory in
      #expect(directory == "source")
      #expect(command.executable == "swiftly")
      #expect(command.arguments == [
        "run", "swift", "build", "--configuration", "debug", "--swift-sdk", "x86_64-swift-linux-musl",
        "--product", "app", "+6.4.2",
      ])
      return HSRCommandResult(exitCode: 0, output: "built")
    }
    let result = try operations.handle("build", payload: JSONEncoder().encode(request))
    #expect(try JSONDecoder().decode(HSRCommandResult.self, from: result).output == "built")
  }

  @Test("Cargo test forwards the rustup toolchain and filter")
  func cargoTest() throws {
    var request = HSRCargo.Test()
    request.package = "crate"
    request.toolchain = "nightly"
    request.triple = "x86_64-unknown-linux-musl"
    request.name = "library"
    request.filter = "parser"
    let operations = HSRCargoToolsOperations { command, directory in
      #expect(directory == "crate")
      #expect(command.executable == "rustup")
      #expect(command.arguments == [
        "run", "nightly", "cargo", "test", "--manifest-path", "Cargo.toml",
        "--target", "x86_64-unknown-linux-musl", "--package", "library", "--", "parser",
      ])
      return HSRCommandResult(exitCode: 0, output: "passed")
    }
    let result = try operations.handle("test", payload: JSONEncoder().encode(request))
    #expect(try JSONDecoder().decode(HSRCommandResult.self, from: result).output == "passed")
  }
}
