import AlightUIOutsiderUI
import SwiftUI

/// Every skill of one list, pushed from its "›" title.
struct SkillListPage: View {
  let title: String
  let skills: [Skill]

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(skills) { SkillRow(skill: $0) }
      }
      .padding(.horizontal, AppsStyle.margin)
      .padding(.vertical, 12)
    }
    .alightSurface(.page)
    .navigationTitle(title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
