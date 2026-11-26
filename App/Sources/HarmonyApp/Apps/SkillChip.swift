import SwiftUI

/// A skill a plugin brings, as an outlined capsule with the skill mark.
struct SkillChip: View {
  let skill: PluginSkill

  var body: some View {
    HStack(spacing: 10) {
      SkillMark(size: 20)
      Text(skill.name)
        .font(AppsStyle.body)
        .foregroundStyle(.primary)
    }
    .padding(.leading, 14)
    .padding(.trailing, 18)
    .frame(height: 40)
    .overlay(Capsule().strokeBorder(AppsStyle.hairline, lineWidth: 1))
  }
}
