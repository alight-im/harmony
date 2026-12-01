import HarmonyCore

/// Turns V1 pages into `pages` rows.
enum PageMapper {
  /// Empty `parent`, `icon` and `section` become nil; the JSON text V1 stored becomes typed blocks as
  /// migration 3 types them (docs/PAGES.md, Migration 3), V1's editor JSON kept in `legacyBlocks`.
  /// `project` is the V1 project when it became one, else nil.
  ///
  /// - Throws: when a page's blocks are not JSON or break a page rule.
  static func map(owner: String, pages: [LegacyPage], projects: ProjectMapper.Result) throws -> [PageRecord] {
    try pages.map { page in
      let conversion = try LegacyPageBlocks.convert(page.blocks)
      try PageRules.check(title: page.title, blocks: conversion.blocks)
      return PageRecord(
        owner: owner,
        page: page.id,
        parent: page.parent.isEmpty ? nil : page.parent,
        title: page.title,
        icon: page.icon.isEmpty ? nil : page.icon,
        section: page.section.isEmpty ? nil : page.section,
        blocks: conversion.blocks,
        order: page.order,
        project: projects.project(page.project),
        legacyBlocks: conversion.legacy,
        created: page.created,
        updated: page.updated
      )
    }
  }
}
