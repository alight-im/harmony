#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing
@testable import HarmonyHSR

@Suite struct VideoToolboxTests {
  static let actions = ["inspect", "thumbnail", "contactSheet", "sample", "trim", "crop", "proxy", "transcode", "extractAudio"]

  @Test func moduleHasExactlyTheNineLocalActions() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/HSRVideoToolbox/VideoToolbox.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    let result = try ScriptInterfaceExtractor(app: "video-toolbox", module: "HSRVideoToolbox")
      .extract(sources: [(file.path, source)])
    #expect(result.warnings.isEmpty)
    let functions = result.interface.functions
    #expect(Set(functions.map(\.operation)) == Set(Self.actions))
    let sheet = try #require(result.interface.types.first { $0.name == "HSRVideoToolbox.Sheet" })
    guard case .request(let options) = sheet.kind else {
      Issue.record("Contact sheet options must remain order-independent.")
      return
    }
    #expect(Set(options.map(\.name)) == ["start", "duration", "columns", "rows", "width"])
    for function in functions {
      #expect(function.machine == nil)
      #expect(function.plugin == "video-toolbox")
      #expect(function.name == function.operation)
      #expect(function.returns == (function.name == "inspect" ? "HSRVideoInfo" : "HSRVideoOutput"))
    }
  }

  @Test func allOperationsSurviveTypedTransport() throws {
    let file = "clips/day one.mov"
    let requests: [HSRVideoRequest] = [
      .init(input: file), .init(input: file, output: "frame.jpg", start: 5, width: 640),
      .init(input: file, output: "sheet.jpg", start: 0, columns: 4, rows: 3, width: 240),
      .init(input: file, output: "detail.jpeg", start: 5, duration: 2, frames: 8, width: 320),
      .init(input: file, output: "trim.mp4", start: 0, duration: 600),
      .init(input: file, output: "crop.mp4", x: 2, y: 4, width: 480, height: 320),
      .init(input: file, output: "preview.mp4", width: 960), .init(input: file, output: "clip.mp4"),
      .init(input: file, output: "audio.m4a"),
    ]
    for (action, value) in zip(Self.actions, requests) {
      let decoded = try HSRWire.decode(HSRVideoRequest.self, from: HSRWire.encode(value))
      #expect(decoded == value)
      try decoded.validate(operation: action)
    }
  }

  @Test func malformedAndOutOfBoundsCallsAreRejected() {
    for name in ["/private/movie", "https://example.org", "x/../y", "x\\y", "a//b", "x/\u{0}"] {
      #expect(throws: HSRToolError.self) { try HSRVideoRequest(input: name).validate(operation: "inspect") }
    }
    let invalid: [(String, HSRVideoRequest)] = [
      ("inspect", .init(input: "movie", output: "file.mp4")),
      ("thumbnail", .init(input: "movie", output: "pic.jpg", start: .nan, width: 64)),
      ("thumbnail", .init(input: "movie", output: "pic.jpg", start: 7200.0.nextDown, width: 64)),
      ("contactSheet", .init(input: "movie", output: "grid.jpg", start: 7199.9999994, columns: 1, rows: 1, width: 64)),
      ("contactSheet", .init(input: "movie", output: "grid.jpg", start: 0, duration: 1e-7, columns: 1, rows: 1, width: 64)),
      ("sample", .init(input: "movie", output: "pic.jpg", start: 1, duration: 1e-7, frames: 1, width: 64)),
      ("trim", .init(input: "movie", output: "a.mp4", start: 0, duration: 1e-7)),
      ("contactSheet", .init(input: "movie", output: "grid.jpg", start: 0, columns: .max, rows: 7, width: 64)),
      ("sample", .init(input: "movie", output: "pic.jpg", start: 0, duration: 1, frames: 37, width: 64)),
      ("crop", .init(input: "movie", output: "a.mp4", x: 3, y: 0, width: 80, height: 80)),
      ("trim", .init(input: "movie", output: "a.mp4", start: 0, duration: 601)),
      ("proxy", .init(input: "movie", output: "a.mp4", width: 1919)),
      ("transcode", .init(input: "movie", output: "a.mp4", duration: 5)),
      ("extractAudio", .init(input: "movie", output: "a.mp4")),
      ("process.run", .init(input: "movie", output: "a.mp4")),
    ]
    for (operation, request) in invalid {
      #expect(throws: HSRToolError.self) { try request.validate(operation: operation) }
    }
  }

  @Test func pluginCannotBorrowOtherCapabilitiesOrForwardTheCall() throws {
    let router = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 1,
      appData: { app, operation, _ in
        #expect(app == "video-toolbox" && operation == "video.inspect")
        return try HSRWire.encode(true)
      }, relay: { _, _ in
        Issue.record("A video call reached a relay")
        return Data()
      })
    let plugins = HSRPluginModuleSession(known: [:])
    let payload = try HSRWire.encode(HSRVideoRequest(input: "movie.mov"))
    let call = try HSRRemoteCall.request(plugin: "HSR", operation: "video.inspect", payload: payload, appID: "video-toolbox")
    for caller in [nil, "other"] as [String?] {
      let denied = router.respond(to: call, fromApp: caller, plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    let reply = router.respond(to: call, fromApp: "video-toolbox", plugins: plugins)
    #expect(try HSRWire.decode(Bool.self, from: HSRRemoteCall.payload(of: reply)))
    for operation in ["video.execute", "process.run", "files.read", "acs.apply"] {
      let other = try HSRRemoteCall.request(plugin: "HSR", operation: operation, payload: payload, appID: "video-toolbox")
      let denied = router.respond(to: other, fromApp: "video-toolbox", plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    let forwarded = try HSRRemoteCall.request(plugin: "video-toolbox", operation: "inspect",
      payload: payload, appID: nil, on: "other")
    #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: router.respond(to: forwarded)) }
  }
}
#endif
