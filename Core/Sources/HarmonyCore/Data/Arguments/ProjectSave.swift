/// Arguments of `harmony-project-save`: the project as it should be.
public struct ProjectSave: Codable, Sendable, Equatable {
  /// The project id, a lowercase UUID the app made.
  public var project: String
  public var title: String
  /// What the project is about; empty or nil leaves it without one.
  public var description: String?
  /// True archives the project (keeping the first archive time), false restores it.
  public var archived: Bool
  /// True pins the project to the top of the list (keeping the first pin
  /// time), false unpins it; nil keeps it as it is (an app built before
  /// project pins never sends it).
  public var pinned: Bool?
  /// The time of the change, in milliseconds since 1970.
  public var at: Int64

  public init(
    project: String, title: String, description: String? = nil, archived: Bool = false, pinned: Bool? = nil,
    at: Int64
  ) {
    self.project = project
    self.title = title
    self.description = description
    self.archived = archived
    self.pinned = pinned
    self.at = at
  }
}

/// Arguments of `harmony-project-delete`.
public struct ProjectTarget: Codable, Sendable, Equatable {
  public var project: String
  public init(project: String) { self.project = project }
}
