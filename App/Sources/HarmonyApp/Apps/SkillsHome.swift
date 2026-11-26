import SwiftUI

/// The skills half of the Apps page: installed skills and the ones this
/// account wrote; while searching, the matching skills.
struct SkillsHome: View {
  let query: String
  let open: (AppsDestination) -> Void
  @Environment(AppModel.self) private var app

  var body: some View {
    let library = app.apps
    let installed = AppsSearch.filter(library.installedSkills, by: query)
    let own = AppsSearch.filter(library.ownSkills, by: query)
    VStack(alignment: .leading, spacing: 0) {
      if library.skills.isEmpty {
        AppsEmptyView(
          title: "No skills yet",
          message: "Skills you install or write appear here.",
          systemImage: "square.stack.3d.up")
      } else if installed.isEmpty && own.isEmpty {
        ContentUnavailableView.search(text: query)
          .padding(.top, 60)
      } else {
        if !installed.isEmpty {
          AppsShelfTitle(title: "Installed") { open(.installedSkills) }
            .padding(.top, 14)
            .padding(.bottom, 6)
          ForEach(installed) { SkillRow(skill: $0) }
        }
        if !own.isEmpty {
          AppsShelfTitle(title: "Created by me")
            .padding(.top, 40)
            .padding(.bottom, 6)
          ForEach(own) { SkillRow(skill: $0) }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
