import SwiftUI

struct SkillRow: View {
  let skill: Skill

  var body: some View {
    Label {
      VStack(alignment: .leading) {
        Text(skill.name)
        Text(skill.summary).font(.subheadline).foregroundStyle(.secondary)
      }
    } icon: {
      PluginIconView(icon: skill.icon, size: 30)
    }
    .accessibilityElement(children: .combine)
  }
}
