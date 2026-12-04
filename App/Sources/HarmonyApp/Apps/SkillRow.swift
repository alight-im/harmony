import SwiftUI

struct SkillRow: View {
  let skill: Skill

  var body: some View {
    HStack(spacing: 14) {
      PluginIconView(icon: skill.icon, size: AppsStyle.rowIcon)
      VStack(alignment: .leading) {
        Text(skill.name)
        Text(skill.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .frame(minHeight: 72)
    .accessibilityElement(children: .combine)
  }
}
