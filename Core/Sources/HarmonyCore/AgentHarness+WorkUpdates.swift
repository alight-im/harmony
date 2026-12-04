import AI
import Foundation

extension AgentHarness {
  /// What `messages` do not yet tell of the functions the conversation loaded
  /// and of the machines that are online, as the texts to add to them.
  ///
  /// They are messages and never instructions: a change in the instructions
  /// makes the provider read the whole conversation after them again.
  func workUpdates(_ work: AgentWorkTools?, missingFrom messages: [AI.Message]) throws -> [String] {
    guard let work else { return [] }
    let told = messages.flatMap(Self.userTexts)
    var updates: [String] = []
    let loaded = work.loaded.filter { tool in !told.contains { $0.contains(tool) } }
    let skills = work.skills.filter { skill in !told.contains { $0.contains(skill) } }
    if !loaded.isEmpty || !skills.isEmpty {
      updates.append(try promptLibrary.render(section: AgentPromptLibrary.loadedToolsSection, values: [
        "tools": loaded.joined(separator: "\n\n"), "skills": skills.joined(separator: "\n\n"),
      ]))
    }
    if !work.machines.isEmpty {
      let machines = try promptLibrary.render(section: AgentPromptLibrary.machinesSection, values: [
        "machines": work.machines.map { "- \($0)" }.joined(separator: "\n")
      ])
      // Machines come and go, so only the newest list counts.
      let heading = machines.prefix { !$0.isNewline }
      if told.last(where: { $0.contains(heading) })?.contains(machines) != true { updates.append(machines) }
    }
    return try updates.map {
      try promptLibrary.render(section: AgentPromptLibrary.workUpdateSection, values: ["update": $0])
    }
  }

  private static func userTexts(of message: AI.Message) -> [String] {
    guard case .user(let parts) = message else { return [] }
    return parts.compactMap { if case .text(let part) = $0 { part.text } else { nil } }
  }
}
