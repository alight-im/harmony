#if os(macOS) || os(Linux)
import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing
@testable import HarmonyHSR

@Suite struct FileToolboxTests {
  @Test func ordinaryWorkScriptsGetSevenLocalActions() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/HSRFileToolbox/FileToolbox.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    let result = try ScriptInterfaceExtractor(app: "file-toolbox", module: "HSRFileToolbox")
      .extract(sources: [(file.path, source)])
    #expect(result.warnings.isEmpty)
    let functions = result.interface.functions
    #expect(Set(functions.map(\.operation)) == ["formats", "convert", "inspect", "image", "pdf", "encode", "decode"])
    for function in functions {
      #expect(function.machine == nil)
      #expect(function.plugin == "file-toolbox")
      #expect(function.name == function.operation)
      let expected = ["formats": "[String]", "inspect": "HSRFileInfo"]
      #expect(function.returns == expected[function.name, default: "HSRFileOutput"])
    }
  }

  @Test func formatsRoundTripAndPagesKeepTheirOrder() throws {
    let lookup = HSRFileToolboxRequest(input: "tar.gz")
    #expect(try lookup.checked(operation: "formats") == .formats("tar.gz"))
    let conversion = HSRFileToolboxRequest(input: "media/movie.mp4", output: "audio.mp3")
    #expect(try conversion.checked(operation: "convert") == .convert("media/movie.mp4", "audio.mp3"))
    for format in HSRImageFormat.allCases {
      let output = "converted." + format.rawValue
      let request = HSRFileToolboxRequest(input: "source", output: output, format: format, quality: 90)
      let decoded = try HSRWire.decode(HSRFileToolboxRequest.self, from: HSRWire.encode(request))
      #expect(try decoded.checked(operation: "image") == .image("source", output, format, 90))
    }
    for encoding in HSRFileEncoding.allCases {
      let request = HSRFileToolboxRequest(input: "source", output: "result", encoding: encoding)
      #expect(try request.checked(operation: "encode") == .encode("source", "result", encoding))
      #expect(try request.checked(operation: "decode") == .decode("source", "result", encoding))
    }
    let pages = ["z.png", "a.jpeg", "diagram.jxl"]
    let pdf = HSRFileToolboxRequest(inputs: pages, output: "ordered.pdf", quality: 100)
    #expect(try pdf.checked(operation: "pdf") == .pdf(pages, "ordered.pdf", 100))
  }

  @Test func rejectsUnsafeFilenamesAndInconsistentOptions() {
    let invalid: [(String, HSRFileToolboxRequest)] = [
      ("formats", .init(input: "dir/file.mp4")),
      ("formats", .init(input: "tar..gz")),
      ("formats", .init(input: "MP4")),
      ("formats", .init(input: "-help")),
      ("formats", .init(input: "csv", output: "data.tsv")),
      ("convert", .init(input: "file.csv", output: "file.csv")),
      ("convert", .init(input: "file.csv", output: "../file.tsv")),
      ("convert", .init(input: "file.csv", output: "file.tsv", quality: 90)),
      ("inspect", .init(input: "file:///private")),
      ("inspect", .init(input: "folder/../secret")),
      ("image", .init(input: "in", output: "out.jpeg", format: .jxl, quality: 90)),
      ("image", .init(input: "in", output: "out.png", format: .png, quality: 101)),
      ("pdf", .init(inputs: ["image.png", "/outside.jpg"], output: "a.pdf", quality: 80)),
      ("pdf", .init(inputs: Array(repeating: "in.png", count: 17), output: "a.pdf", quality: 80)),
      ("encode", .init(input: "file", output: "file", encoding: .gzip)),
      ("decode", .init(input: "file", output: "out", quality: 1, encoding: .hex)),
      ("process.run", .init(input: "in", output: "out")),
    ]
    for (operation, request) in invalid {
      #expect(throws: HSRToolError.self) { try request.validate(operation: operation) }
    }
  }

  @Test func onlyTheFilePluginCanEnterItsHostCapability() throws {
    let router = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 1,
      appData: { app, operation, _ in
        #expect(app == "file-toolbox" && operation == "fileToolbox.inspect")
        return try HSRWire.encode(true)
      })
    let plugins = HSRPluginModuleSession(known: [:])
    let payload = try HSRWire.encode(HSRFileToolboxRequest(input: "file.png"))
    let call = try HSRRemoteCall.request(plugin: "HSR", operation: "fileToolbox.inspect",
      payload: payload, appID: "file-toolbox")
    for caller in [nil, "video-toolbox", "third-party"] as [String?] {
      let denied = router.respond(to: call, fromApp: caller, plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
    let reply = router.respond(to: call, fromApp: "file-toolbox", plugins: plugins)
    #expect(try HSRWire.decode(Bool.self, from: HSRRemoteCall.payload(of: reply)))
    for operation in ["video.inspect", "process.run", "files.write", "fileToolbox.run"] {
      let other = try HSRRemoteCall.request(plugin: "HSR", operation: operation, payload: payload, appID: "file-toolbox")
      let denied = router.respond(to: other, fromApp: "file-toolbox", plugins: plugins)
      #expect(throws: HSRPluginCallError.self) { try HSRRemoteCall.payload(of: denied) }
    }
  }
}
#endif
