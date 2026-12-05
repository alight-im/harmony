import AlightPaperKit
import KwiftDB

extension FileRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = FileRecord
    public var owner: String
    public var file: String
    public init(owner: String, file: String) { self.owner = owner; self.file = file }
    public var values: [Value] { [.text(owner), .text(file)] }
  }
  public static var table: HarmonyTable { .files }
  public var key: Key { Key(owner: owner, file: file) }
}

extension ArtifactRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ArtifactRecord
    public var owner: String
    public var artifact: String
    public init(owner: String, artifact: String) { self.owner = owner; self.artifact = artifact }
    public var values: [Value] { [.text(owner), .text(artifact)] }
  }
  public static var table: HarmonyTable { .artifacts }
  public var key: Key { Key(owner: owner, artifact: artifact) }
}

extension PageRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PageRecord
    public var owner: String
    public var page: String
    public init(owner: String, page: String) { self.owner = owner; self.page = page }
    public var values: [Value] { [.text(owner), .text(page)] }
  }
  public static var table: HarmonyTable { .pages }
  public var key: Key { Key(owner: owner, page: page) }
}

extension ConversationContextRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ConversationContextRecord
    public var owner: String
    public var conversation: String
    public init(owner: String, conversation: String) { self.owner = owner; self.conversation = conversation }
    public var values: [Value] { [.text(owner), .text(conversation)] }
  }
  public static var table: HarmonyTable { .conversationContexts }
  public var key: Key { Key(owner: owner, conversation: conversation) }
}

extension WorkFolderRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = WorkFolderRecord
    public var owner: String
    public var folder: String
    public init(owner: String, folder: String) { self.owner = owner; self.folder = folder }
    public var values: [Value] { [.text(owner), .text(folder)] }
  }
  public static var table: HarmonyTable { .workFolders }
  public var key: Key { Key(owner: owner, folder: folder) }
}
