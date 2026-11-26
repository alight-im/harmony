import Foundation

/// This server's `urn:uuid:` id for Sign in with ChatGPT
/// (`ext_agent_host_id`), made once and kept in `openai-host-id` in the data
/// directory so every sign-in names the same host.
enum OpenAIHostID {
  static func load(in dataDirectory: URL) throws -> String {
    let file = dataDirectory.appending(path: "openai-host-id")
    if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
      let saved = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
      guard saved.hasPrefix("urn:uuid:") else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: file.path(percentEncoded: false)])
      }
      return saved
    }
    let made = "urn:uuid:" + UUID().uuidString.lowercased()
    try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
    try Data(made.utf8).write(to: file, options: .atomic)
    return made
  }
}
