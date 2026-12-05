import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

@Suite("Alight Account script interface")
struct AlightInterfaceTests {
  @Test("The account plugin exports seat options and a review that accepts only the organization ID")
  func account() throws {
    let directory = ScriptInterfaceExtractionTests.sdk.appending(path: "HSRAlight", directoryHint: .isDirectory)
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
      .filter { $0.hasSuffix(".swift") }.sorted()
    let sources = try files.map { try ScriptInterfaceExtractionTests.source("HSRAlight/" + $0) }
    let api = try ScriptInterfaceExtractor(app: "alight-account", module: "HSRAlight")
      .extract(sources: sources).interface
    for operation in ["picture", "setPicture", "removePicture"] {
      let function = try #require(api.functions.first { $0.name == operation })
      #expect(function.plugin == "alight-account")
      #expect(function.operation == operation)
      if operation != "picture" { #expect(function.returns == "HSRAlightReview") }
    }
    let invitation = try #require(api.functions.first { $0.name == "joinBusiness" })
    #expect(invitation.plugin == "alight-account")
    #expect(invitation.operation == "joinBusiness")
    #expect(invitation.request == "organization")
    #expect(invitation.returns == "HSRAlightReview")
    let seats = try #require(api.types.first { $0.name == "HSRAlight.Seats" })
    guard case .request(let fields) = seats.kind else {
      Issue.record("Seat listing must use a typed request")
      return
    }
    #expect(fields.contains { $0.name == "kind" && $0.type == "HSRAlightSeatKind" })
    #expect(fields.contains { $0.name == "after" && $0.type == "String?" })
  }
}
