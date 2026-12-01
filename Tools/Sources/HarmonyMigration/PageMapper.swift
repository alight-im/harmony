import HarmonyCore

/// Turns V1 pages into `pages` rows.
enum PageMapper {
  /// Empty `parent`, `icon` and `section` become nil; `blocks` stays the JSON text V1 stored. `project` is the
  /// V1 project when it became one, else nil.
  static func map(owner: String, pages: [LegacyPage], projects: ProjectMapper.Result) -> [PageRecord] {
    pages.map { page in
      PageRecord(
        owner: owner,
        page: page.id,
        parent: page.parent.isEmpty ? nil : page.parent,
        title: page.title,
        icon: page.icon.isEmpty ? nil : page.icon,
        section: page.section.isEmpty ? nil : page.section,
        blocks: page.blocks,
        order: page.order,
        project: projects.project(page.project),
        created: page.created,
        updated: page.updated
      )
    }
  }
}
