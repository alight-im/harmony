import SwiftUI

/// A skill in a list: icon, name and a one-line summary, then "•••".
struct SkillRow: View {
  let skill: Skill

  var body: some View {
    HStack(spacing: 16) {
      PluginIconView(icon: skill.icon, size: AppsStyle.skillIcon)
      VStack(alignment: .leading, spacing: 3) {
        Text(skill.name)
          .font(AppsStyle.rowTitle)
          .foregroundStyle(.primary)
        Text(skill.summary)
          .font(AppsStyle.rowDetail)
          .foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .truncationMode(.tail)
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "ellipsis")
        .font(.system(size: 17, weight: .bold))
        .foregroundStyle(.secondary)
        .frame(width: 36, height: 44)
        .accessibilityHidden(true)
    }
    .frame(minHeight: AppsStyle.rowPitch)
    .accessibilityElement(children: .combine)
  }
}
