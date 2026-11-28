import SwiftUI

/// A rendering engine a browser tab can use.
///
/// WebKit is the only engine phase 1 runs; Ladybird is part of the synced
/// model now so a per-site choice written by a later client has a stable
/// spelling.
enum BrowserEngine: String, Codable, Sendable, CaseIterable {
  case webKit
  case ladybird
}

/// The colors a browser space can carry as its identity.
enum BrowserSpaceColor: String, Codable, Sendable, CaseIterable, Identifiable {
  case blue
  case purple
  case pink
  case red
  case orange
  case yellow
  case green
  case gray

  var id: String { rawValue }

  /// The color drawn for the identity.
  var color: Color {
    switch self {
    case .blue: .blue
    case .purple: .purple
    case .pink: .pink
    case .red: .red
    case .orange: .orange
    case .yellow: .yellow
    case .green: .green
    case .gray: .gray
    }
  }
}

/// The icons a browser space can carry as its identity.
enum BrowserSpaceIcon: String, Codable, Sendable, CaseIterable, Identifiable {
  case compass
  case briefcase
  case person
  case house
  case star
  case folder
  case book
  case hammer

  var id: String { rawValue }

  /// The SF Symbol drawn for the identity.
  var systemImage: String {
    switch self {
    case .compass: "compass"
    case .briefcase: "briefcase"
    case .person: "person"
    case .house: "house"
    case .star: "star"
    case .folder: "folder"
    case .book: "book"
    case .hammer: "hammer"
    }
  }
}
