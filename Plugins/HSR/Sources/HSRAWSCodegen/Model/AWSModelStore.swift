import Foundation

#if canImport(Compression)
  import Compression
#endif

/// The pinned AWS models (AWSModels/, written by `scripts/pin-aws-models.sh`):
/// one folder per service holding botocore's files, xz-compressed, and the
/// CLI's names for it. VERSION names the AWS CLI they were pinned from.
public struct AWSModelStore: Sendable {
  /// The models folder.
  public let directory: URL

  /// The store at `directory`.
  ///
  /// - Throws: ``AWSCodegenError/modelsMissing(_:)`` when it holds no VERSION.
  public init(directory: URL) throws {
    guard FileManager.default.fileExists(atPath: directory.appending(path: "VERSION").path(percentEncoded: false)) else {
      throw AWSCodegenError.modelsMissing(directory.path(percentEncoded: false))
    }
    self.directory = directory
  }

  /// The AWS CLI the models were pinned from, such as `aws-cli/2.38.1`.
  public func version() throws -> String {
    try String(contentsOf: directory.appending(path: "VERSION"), encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Every pinned service's model name (`ec2`, `s3`, …), sorted.
  public func serviceNames() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
      .filter { name in
        var isDirectory: ObjCBool = false
        let path = directory.appending(path: name).path(percentEncoded: false)
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
      }
      .sorted()
  }

  /// One service's models.
  func load(_ name: String) throws -> AWSServiceModels {
    let folder = directory.appending(path: name, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
      throw AWSCodegenError.unknownService(name)
    }
    let decoder = JSONDecoder()
    func read<Value: Decodable>(_ file: String, as type: Value.Type) throws -> Value? {
      let url = folder.appending(path: "\(file).xz")
      guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
      do {
        return try decoder.decode(type, from: try Self.decompress(url))
      } catch let error as AWSCodegenError {
        throw error
      } catch {
        throw AWSCodegenError.unreadableModel(service: name, file: file, reason: "\(error)")
      }
    }
    guard let service = try read("service-2.json", as: BotocoreService.self) else {
      throw AWSCodegenError.unreadableModel(service: name, file: "service-2.json", reason: "missing")
    }
    let cliURL = folder.appending(path: "cli.tsv.xz")
    let cli = try AWSCLICommands(String(decoding: try Self.decompress(cliURL), as: UTF8.self))
    return AWSServiceModels(
      name: name, service: service, paginators: try read("paginators-1.json", as: BotocorePaginators.self),
      waiters: try read("waiters-2.json", as: BotocoreWaiters.self), cli: cli)
  }

  /// The bytes of an xz file: Apple's Compression decodes it where it
  /// exists; elsewhere (Linux build hosts) the system's `xz` does.
  static func decompress(_ url: URL) throws -> Data {
    let compressed = try Data(contentsOf: url)
    #if canImport(Compression)
      do {
        return try (compressed as NSData).decompressed(using: .lzma) as Data
      } catch {
        throw AWSCodegenError.decompressionFailed(url.lastPathComponent, "\(error)")
      }
    #else
      let process = Process()
      process.executableURL = URL(filePath: "/usr/bin/env")
      process.arguments = ["xz", "-dc", url.path(percentEncoded: false)]
      let output = Pipe()
      process.standardOutput = output
      try process.run()
      let data = try output.fileHandleForReading.readToEnd() ?? Data()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else {
        throw AWSCodegenError.decompressionFailed(url.lastPathComponent, "xz exited with \(process.terminationStatus)")
      }
      return data
    #endif
  }
}

/// One service's botocore models and CLI names.
struct AWSServiceModels: Sendable {
  var name: String
  var service: BotocoreService
  var paginators: BotocorePaginators?
  var waiters: BotocoreWaiters?
  var cli: AWSCLICommands
}
