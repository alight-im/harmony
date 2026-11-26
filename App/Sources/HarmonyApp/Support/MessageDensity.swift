import SwiftUI

/// How tightly messages are laid out in a conversation.

enum MessageDensity: String, CaseIterable, Identifiable {
  case comfortable
  case compact

  var id: String { rawValue }

  var messageSpacing: CGFloat {
    switch self {
    case .comfortable: 24
    case .compact: 12
    }
  }

  var listVerticalPadding: CGFloat {
    switch self {
    case .comfortable: 18
    case .compact: 10
    }
  }

  var bubblePadding: CGFloat {
    switch self {
    case .comfortable: 12
    case .compact: 8
    }
  }

  var bubbleInternalSpacing: CGFloat {
    switch self {
    case .comfortable: 8
    case .compact: 4
    }
  }
}
