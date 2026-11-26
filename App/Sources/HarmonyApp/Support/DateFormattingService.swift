import Foundation

/// Short relative dates ("2 hr. ago") for list rows.
/// Ported from pre-KLF `Services/DateFormattingService.swift`.
struct DateFormattingService {
  private let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return formatter
  }()

  func relative(_ date: Date) -> String {
    relativeFormatter.localizedString(for: date, relativeTo: Date())
  }
}
