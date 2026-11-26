import HarmonyCore

/// Turns V1 projects into `projects` rows.
enum ProjectMapper {
  /// The projects, and the two V1 projects that are not projects.
  struct Result {
    var projects: [ProjectRecord]
    /// The V1 project named by the `work.project` setting, or nil.
    var work: String?
    /// The first V1 project named `Local`, the personal space, or nil.
    var local: String?

    /// The id of `project` when it became a project, else nil (Work, Local, or a project that does not exist).
    func project(_ project: String) -> String? {
      projects.contains { $0.project == project } ? project : nil
    }
  }

  /// Maps `projects` for `owner`.
  ///
  /// - The project named by the `work.project` setting (Work) and the first one named `Local` are not projects.
  /// - `instructions` become `description` (nil when empty); `archived` is `updated` when true, else nil.
  static func map(owner: String, projects: [LegacyProject], settings: LegacySettings, consumed: inout Set<String>) -> Result {
    let workID = settings["work.project"]?.text("id") ?? ""
    if settings["work.project"] != nil { consumed.insert("work.project") }
    var result = Result(
      projects: [], work: workID.isEmpty ? nil : workID, local: projects.first { $0.name == "Local" }?.id)
    for project in projects where project.id != result.work && project.id != result.local {
      result.projects.append(
        ProjectRecord(
          owner: owner,
          project: project.id,
          title: project.name,
          description: project.instructions.isEmpty ? nil : project.instructions,
          archived: project.archived ? project.updated : nil,
          created: project.created,
          updated: project.updated
        ))
    }
    return result
  }
}
