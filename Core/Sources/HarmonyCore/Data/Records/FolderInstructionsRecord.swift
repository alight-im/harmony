/// One row of the `folder_instructions` table: what the folder a Work
/// conversation works in told the agent, kept so every reply gives the model
/// the same text and its prompt stays cached (docs/DATA.md, Folder
/// instructions). Written by the server alone.
public struct FolderInstructionsRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var conversation: String
  /// The folder it was read from.
  public var folder: String
  /// The computer it was read on, a tunnel device id.
  public var device: String
  public var text: String?
  public var textCut: Bool
  public var skills: [FolderInstructions.Skill]
  public var moreSkills: Bool
  /// What the computer left out, and why; nil when nothing.
  public var problem: String?
  /// When it was read, in milliseconds since 1970.
  public var read: Int64
  /// Set once the history compacted: the next reply reads the folder again.
  public var stale: Bool?

  public init(
    owner: String, conversation: String, folder: String, device: String, contents: FolderInstructions.Contents,
    problem: String? = nil, read: Int64, stale: Bool? = nil
  ) {
    self.owner = owner
    self.conversation = conversation
    self.folder = folder
    self.device = device
    text = contents.instructions
    textCut = contents.instructionsCut
    skills = contents.skills
    moreSkills = contents.moreSkills
    self.problem = problem
    self.read = read
    self.stale = stale
  }

  public var contents: FolderInstructions.Contents {
    FolderInstructions.Contents(
      instructions: text, instructionsCut: textCut, skills: skills, moreSkills: moreSkills)
  }
}
