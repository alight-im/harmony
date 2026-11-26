import Foundation

/// One row of the add menu.
struct AddMenuItem: Identifiable {
  let id = UUID()
  let title: String
  let icon: String
  let action: () -> Void
}
