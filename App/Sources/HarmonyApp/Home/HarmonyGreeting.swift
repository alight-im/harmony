import Foundation

/// A welcome for the current time in the person's local calendar.
enum HarmonyGreeting {
  /// Returns the greeting used by new chats and the recent-chats overview.
  static func title(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
    switch calendar.component(.hour, from: date) {
    case 5..<12: String(localized: "Good morning")
    case 12..<17: String(localized: "Good afternoon")
    case 17..<22: String(localized: "Good evening")
    default: String(localized: "Good night")
    }
  }
}
