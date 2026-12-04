import Foundation

extension AgentPromptLibrary {
  /// The part of the instructions a Work folder gives: its `AGENTS.md` and
  /// its skills, between tags nothing in the files can close.
  ///
  /// Each value goes into a section of its own, so a `{{name}}` written in a
  /// file is never filled in.
  func folderInstructions(_ folder: FolderInstructions.Contents, aiBoundary: AgentAIBoundary) throws -> String {
    let section = Self.folderInstructionsSection
    let tag = "folder-instructions"
    var parts: [String] = []
    if let text = folder.instructions {
      parts.append(try render(section: section + ".file", values: ["text": aiBoundary.enclosed(text, in: tag)]))
      if folder.instructionsCut { parts.append(try render(section: section + ".file-cut")) }
    }
    if !folder.skills.isEmpty {
      let lines = folder.skills.map { skill in
        aiBoundary.enclosed("- \(skill.name) (\(skill.path)): \(skill.description)", in: tag)
      }
      parts.append(try render(section: section + ".skills", values: ["skills": lines.joined(separator: "\n")]))
      if folder.moreSkills { parts.append(try render(section: section + ".skills-more")) }
    }
    return try render(section: section, values: ["content": parts.joined(separator: "\n\n")])
  }
}
