#if os(macOS) || os(Linux)
import Foundation
import Testing
@testable import HarmonyHSR

@Suite("Host process input files")
struct HSRProcessInputFileTests {
  @Test("private input can be read twice and is removed")
  func privateInputFile() throws {
    let router = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 10)
    let placeholder = HSRProcessRequest.inputFilePlaceholder
    let input = Data("request body".utf8)
    let output = try router.run(
      HSRProcessRequest(executable: "cat", arguments: [placeholder, placeholder], input: input, inputAsFile: true),
      for: "aws")
    #expect(output.succeeded)
    #expect(output.output == "request bodyrequest body")

    let listing = try router.run(
      HSRProcessRequest(executable: "ls", arguments: ["-l", placeholder], input: input, inputAsFile: true),
      for: "aws")
    #expect(listing.succeeded)
    #expect(listing.output.hasPrefix("-rw-------"))
    let name = try #require(listing.output.split(separator: "/").last)
    let file = URL.temporaryDirectory.appending(path: String(name).trimmingCharacters(in: .whitespacesAndNewlines))
    #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
  }
}
#endif
