import SwiftUI

/// The skills half of the Apps page: installed skills and the ones this
/// account wrote; while searching, the matching skills.
struct SkillsHome: View {
  let query: String
  @Environment(AppModel.self) private var app

  var body: some View {
    let library = app.apps
    let installed = AppsSearch.filter(library.installedSkills, by: query)
    let own = AppsSearch.filter(library.ownSkills, by: query)
    if library.skills.isEmpty {
      ContentUnavailableView("No Skills", systemImage: "square.stack.3d.up")
    } else if installed.isEmpty && own.isEmpty {
      ContentUnavailableView.search(text: query)
    } else {
      if !installed.isEmpty {
        Section("Installed") {
          ForEach(installed.prefix(4)) { SkillRow(skill: $0) }
          if installed.count > 4 {
            NavigationLink("See All") { SkillListPage(title: "Installed", skills: installed) }
          }
        }
      }
      if !own.isEmpty {
        Section("Created by Me") { ForEach(own) { SkillRow(skill: $0) } }
      }
    }
  }
}
