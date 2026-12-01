import HarmonyUI
import SwiftUI

/// The clickable card that stands in for a `create_artifact` / `update_artifact`
/// tool part in the transcript — a rounded box (icon + title + type) that opens
/// the full artifact viewer.
struct ArtifactCardView: View {
  let artifact: ArtifactView
  let onOpen: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 12) {
        ZStack {
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(Color.harmonySystemBackground)
          Image(systemName: glyph)
            .font(.title3)
            .foregroundStyle(.secondary)
        }
        .frame(width: 46, height: 46)

        VStack(alignment: .leading, spacing: 3) {
          Text(artifact.title)
            .font(.body.weight(.medium))
            .lineLimit(1)
            .foregroundStyle(.primary)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.body.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(10)
      .background(
        Color.harmonySurface,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
      )
      .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    .buttonStyle(.plain)
    .frame(maxWidth: 420, alignment: .leading)
  }

  private var subtitle: String {
    let category: String
    switch artifact.type {
    case .markdown, .text: category = "Document"
    default: category = "Code"
    }
    let version = (artifact.version ?? 1) > 1 ? "v\(artifact.version ?? 1) · " : ""
    return "\(version)\(category) · \(artifact.typeLabel)"
  }

  private var glyph: String {
    switch artifact.type {
    case .html, .react: "rectangle.on.rectangle.angled"
    case .svg: "photo"
    case .mermaid: "square.on.square.dashed"
    case .markdown, .text: "doc.text"
    case .code: "chevron.left.forwardslash.chevron.right"
    }
  }
}
