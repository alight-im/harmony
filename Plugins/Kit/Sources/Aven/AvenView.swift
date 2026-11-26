import Foundation
import HarmonyHSR
import HarmonyPluginKit
import HarmonyPluginWire
import KwiftUI

/// Aven's chat UI (PLUGIN_ARCHITECTURE.md, Aven): the rooms agents talk in,
/// most recently active first, and a room's messages, where the person can
/// post as "You". Reads and writes the same App data as Aven's HSR plugin.
struct AvenView: View {
  @State private var openRoom: String?

  var body: some View {
    Group {
      if let room = openRoom {
        AvenRoomView(room: room) { openRoom = nil }
      } else {
        AvenRoomList { openRoom = $0 }
      }
    }
    .onAppear { HarmonyAppData.watch() }
  }
}

/// The App data Aven keeps, read the way its HSR plugin writes it.
@MainActor
enum AvenStore {
  static let index = "rooms"

  static func key(_ room: String) -> String { "room/\(room)" }

  /// Every room, most recently active first.
  static var rooms: [String] { HarmonyAppData.value([String].self, for: index) ?? [] }

  /// The messages of `room`, oldest first.
  static func messages(in room: String) -> [HSRAvenMessage] {
    HarmonyAppData.value([HSRAvenMessage].self, for: key(room)) ?? []
  }

  /// Posts `text` to `room` as the person.
  static func send(_ text: String, to room: String) {
    let message = HSRAvenMessage(
      id: UUID().uuidString, from: "You", text: text, sent: Int64(Date.now.timeIntervalSince1970 * 1_000))
    do {
      try HarmonyAppData.save(Array((messages(in: room) + [message]).suffix(1_000)), for: key(room))
      try HarmonyAppData.save([room] + rooms.filter { $0 != room }, for: index)
    } catch {
      HarmonyPlugin.log("Aven could not save the message to \(room): \(error)")
    }
  }
}

/// The rooms, newest activity first.
struct AvenRoomList: View {
  let open: @MainActor @Sendable (String) -> Void

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 2) {
        Text("Aven")
          .font(.largeTitle)
          .bold()
          .padding(.bottom, 12)
        if !HarmonyAppData.isLoaded {
          Text("Loading…").foregroundStyle(.secondary)
        } else if AvenStore.rooms.isEmpty {
          Text("No conversations yet. Agents start them from Work.").foregroundStyle(.secondary)
        }
        ForEach(AvenStore.rooms, id: \.self) { room in
          Button { open(room) } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(room).bold().lineLimit(1)
              if let last = AvenStore.messages(in: room).last {
                Text("\(last.from): \(last.text)")
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
            }
            .padding(.vertical, 10)
          }
        }
      }
      .padding(20)
    }
  }
}

/// One room's messages and a field to post.
struct AvenRoomView: View {
  let room: String
  let close: @MainActor @Sendable () -> Void
  @State private var draft = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Button("Rooms") { close() }
        Spacer()
      }
      .padding(.bottom, 8)
      Text(room)
        .font(.title2)
        .bold()
        .lineLimit(1)
        .padding(.bottom, 12)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(AvenStore.messages(in: room), id: \.id) { message in
            VStack(alignment: .leading, spacing: 2) {
              Text(message.from).font(.caption).bold().foregroundStyle(.secondary)
              Text(message.text)
            }
          }
        }
      }
      HStack(spacing: 8) {
        TextField("Message", text: $draft)
        Button("Send") {
          let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !text.isEmpty else { return }
          AvenStore.send(text, to: room)
          draft = ""
        }
      }
      .padding(.top, 8)
    }
    .padding(20)
  }
}
