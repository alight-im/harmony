import AlightUIOutsiderUI
import SwiftUI

/// A message at the top of the composer: a failed send, an attachment problem.
/// Dismissible when `onDismiss` is set.
struct ComposerNoticeBanner: View {
  let text: String
  var onRetry: (() -> Void)?
  var onDismiss: (() -> Void)?

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text(text)
        .font(.alightValue)
        .foregroundStyle(.primary.opacity(0.85))
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      if let onRetry {
        Button(action: onRetry) {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.primary.opacity(0.7))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Retry")
      }
      if let onDismiss {
        Button(action: onDismiss) {
          Image(systemName: "xmark")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.primary.opacity(0.7))
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss")
      }
    }
    .padding(.leading, 14)
    .padding(.trailing, onDismiss == nil ? 14 : 6)
    .padding(.vertical, 10)
    .alightSurface(.tinted(Color.primary.opacity(0.06)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}
