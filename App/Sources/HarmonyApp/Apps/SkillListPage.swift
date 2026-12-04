import AlightUIOutsiderUI
import SwiftUI

/// Every skill of one list, pushed from its "›" title.
struct SkillListPage: View {
  let title: String
  let skills: [Skill]

  var body: some View {
    Form {
      ForEach(skills) { SkillRow(skill: $0) }
    }
    .formStyle(.grouped)
    .navigationTitle(title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
