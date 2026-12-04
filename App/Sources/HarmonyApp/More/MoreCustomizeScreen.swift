import AlightUIOutsiderUI
import SwiftUI

/// Pushed from the More screen's gear button to configure pinned tab bar items
/// and reorder the More cards.
struct MoreCustomizeScreen: View {
  @Environment(AppModel.self) private var app
  @Binding var savedOrder: String

  private var cards: [MoreDestination] { MoreDestination.ordered(savedOrder) }

  var body: some View {
    List {
      Section {
        ForEach(cards) { destination in
          Toggle(
            isOn: Binding(
              get: { app.isPinned(destination) },
              set: { pinned in
                if pinned {
                  app.pin(destination)
                } else {
                  app.unpin(destination)
                }
              }
            )
          ) {
            Label {
              Text(destination.title)
            } icon: {
              Image(systemName: destination.symbol)
                .foregroundStyle(destination.color)
            }
          }
        }
      } header: {
        Text("Tab Bar")
      } footer: {
        Text("Add up to \(AppModel.maxPinnedTabs) shortcuts to the tab bar alongside Home, Bot, and More.")
      }

      Section {
        ForEach(cards) { card in
          Label {
            Text(card.title)
          } icon: {
            Image(systemName: card.symbol)
              .foregroundStyle(card.color)
          }
        }
        .onMove { offsets, destination in
          var order = cards
          order.move(fromOffsets: offsets, toOffset: destination)
          savedOrder = order.map(\.rawValue).joined(separator: ",")
        }
      } header: {
        Text("Card Order")
      } footer: {
        Text("Drag to reorder cards in the More grid.")
      }
    }
    .navigationTitle("Customize")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .environment(\.editMode, .constant(.active))
    #endif
  }
}
