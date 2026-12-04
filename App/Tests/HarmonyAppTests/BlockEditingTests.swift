#if os(iOS)
import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC
import Testing
import UIKit
@testable import HarmonyApp

@MainActor
struct BlockEditingTests {
  @Test func backPreservesThePageHistoryAcrossLayoutChanges() {
    let navigation = PaperNavigation(page: "parent")
    navigation.open("child")
    navigation.adapt(toCompact: false)
    #expect(navigation.selection == "child")
    navigation.path.removeLast()
    #expect(navigation.current == "parent")
    navigation.open("sibling")
    navigation.adapt(toCompact: true)
    #expect(navigation.path == ["parent", "sibling"])
    navigation.path.removeLast()
    #expect(navigation.current == "parent")
    navigation.path.removeLast()
    #expect(navigation.current == nil)
  }

  @Test func returnSplitsAtSelectionAndWaitsForTheDestination() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let replica = try await Replica.harmony(in: directory)
    let transport = QUICSyncTransport(replica: replica, host: "localhost", port: 443, trust: .systemRoots)
    let connection = HarmonyConnection(
      replica: replica, tracking: try ConversationTracking(directory: directory),
      transport: transport, credentials: { throw CancellationError() })
    let library = PaperLibrary(connection: connection, minter: .system)
    let page = PageRecord(owner: "writer", page: "page", title: "Title", created: 1, updated: 1)
    let document = PaperDocument(page: page, library: library)
    document.focusFirstBlock()
    let first = try #require(document.lines.first)
    document.updateText(first.id, markdown: "Hello 🌍 world")
    let coordinator = PaperTextCoordinator()
    let view = PaperUITextView(usingTextLayoutManager: true)
    coordinator.update(line: document.lines[0], document: document, view: view)
    let space = NSRange(location: "Hello 🌍".utf16.count, length: 1)
    #expect(!coordinator.shouldReplace(space, with: "\n"))
    #expect(document.lines.map(\.text) == ["Hello 🌍", "world"])
    let next = try #require(document.lines.last)
    #expect(document.focusRequest?.target == .line(next.id))
    let editor = PaperTextCoordinator()
    let detached = PaperUITextView(usingTextLayoutManager: true)
    editor.update(line: next, document: document, view: detached)
    await Task.yield()
    #expect(document.focusRequest?.target == .line(next.id))
    document.didFocus(.line(first.id))
    #expect(document.focusRequest?.target == .line(next.id))
    document.didFocus(.line(next.id))
    #expect(document.focusRequest == nil)
    #expect(!editor.shouldReplace(NSRange(location: 5, length: 0), with: "\n"))
    #expect(document.lines.map(\.text) == ["Hello 🌍", "world", ""])
    document.endEditing()
    #expect(document.focusRequest == nil)
    try await connection.close()
    try FileManager.default.removeItem(at: directory)
  }
}
#endif
