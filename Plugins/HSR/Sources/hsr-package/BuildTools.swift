import Foundation

/// Runs the tools selected by the build host without a shell.
struct BuildTools {
  let environment: [String: String]

  func executable(_ name: String, override: String? = nil, beside: URL? = nil) throws -> URL {
    let selection = override.flatMap { environment[$0] }
    let configured = selection ?? name
    var candidates: [URL] = []
    if configured.contains("/") || configured.contains("\\") {
      candidates = [URL(filePath: configured)]
    } else {
      #if os(Windows)
        let separator: Character = ";"
        let filename = configured.hasSuffix(".exe") ? configured : "\(configured).exe"
      #else
        let separator: Character = ":"
        let filename = configured
      #endif
      if let beside, selection == nil {
        candidates.append(beside.deletingLastPathComponent().appending(path: filename))
      }
      candidates += (environment["PATH"] ?? "").split(separator: separator).map {
        URL(filePath: String($0), directoryHint: .isDirectory).appending(path: filename)
      }
    }
    guard let url = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
      throw AppBuildError.missingTool(configured)
    }
    return url
  }

  @discardableResult
  static func run(_ tool: URL, _ arguments: [String], capture: Bool = false) throws -> String {
    #if os(macOS) || os(Linux) || os(Windows)
      let process = Process()
      process.executableURL = tool
      process.arguments = arguments
      #if os(macOS)
        process.qualityOfService = .background
      #endif
      let output = capture ? Pipe() : nil
      if let output { process.standardOutput = output }
      try process.run()
      let data = try output?.fileHandleForReading.readToEnd() ?? Data()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else {
        throw AppBuildError.command(tool.lastPathComponent, process.terminationStatus)
      }
      return String(decoding: data, as: UTF8.self)
    #else
      throw AppBuildError.missingTool(tool.lastPathComponent)
    #endif
  }
}
