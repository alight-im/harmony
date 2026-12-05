import Foundation
import HSRAppPackage
import HSRScriptInterfaceExtraction
import Testing

@Suite struct MailScriptInterfaceTests {
  private func extract(_ module: String, app: String) throws -> HSRScriptInterface {
    let directory = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Sources/HarmonyHSR/\(module)", directoryHint: .isDirectory)
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
      .filter { $0.hasSuffix(".swift") }.sorted().map { directory.appending(component: $0) }
    try #require(!files.isEmpty, "Missing Swift sources for \(module) at \(directory.path)")
    let sources = try files.map { (path: $0.path(percentEncoded: false), text: try String(contentsOf: $0, encoding: .utf8)) }
    return try ScriptInterfaceExtractor(app: app, module: module).extract(sources: sources).interface
  }

  @Test func personalToolsAreLocalAndRequireSeparateConfirmation() throws {
    let interface = try extract("HSRMail", app: "mail")
    try HSRScriptInterfaceRules.validateForPackaging(interface)
    let previews: Set<String> = ["claim", "markRead", "markUnread", "move", "send", "reply"]
    let tools = previews.union(["mailbox", "threads", "messages", "confirm"])
    #expect(Set(interface.functions.map(\.name)) == tools)
    for tool in interface.functions {
      #expect(tool.plugin == "mail")
      #expect(tool.machine == nil)
      #expect(tool.operation == tool.name)
      if previews.contains(tool.name) { #expect(tool.returns == "HSRMailPreview") }
      if tool.name == "confirm" { #expect(tool.returns == "HSRMailReceipt") }
    }
  }

  @Test func administrationUsesRegionalACSOperations() throws {
    let interface = try extract("HSRACS", app: "acs")
    let operations = [
      "mailStatus": "mail.status", "bindMailService": "mail.bindService",
      "grantSubscription": "subscriptions.grant", "revokeSubscription": "subscriptions.revoke",
    ]
    for (name, operation) in operations {
      let tool = try #require(interface.functions.first { $0.name == name })
      #expect(tool.operation == operation)
      #expect(tool.plugin == "acs")
      #expect(tool.machine == "machine")
      #expect(tool.parameters.contains { $0.name == "region" })
      try HSRScriptInterfaceRules.validateForPackaging(HSRScriptInterface(module: interface.module, functions: [tool]))
    }
  }
}
