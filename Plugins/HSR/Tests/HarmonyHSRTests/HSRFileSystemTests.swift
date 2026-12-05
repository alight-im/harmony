import Foundation
@testable import HarmonyHSR
import Testing

@Suite("HSR file operations")
struct HSRFileSystemTests {
  @Test("batch validates every file before changing any file")
  func batchValidationIsAllBeforeWrite() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    try files.write("let first = 1\n", to: "First.swift")
    try files.write("let second = 2\n", to: "Second.swift")

    #expect(throws: HSRReplacementError.matchCount(path: "Second.swift", expected: 1, found: 0)) {
      try StringReplaceBatch.apply([
        HSRTextReplacement(path: "First.swift", find: "1", replace: "10"),
        HSRTextReplacement(path: "Second.swift", find: "missing", replace: "3"),
      ], in: files)
    }
    #expect(try files.read("First.swift") == "let first = 1\n")
    #expect(try files.read("Second.swift") == "let second = 2\n")
  }

  @Test("batch applies disjoint replacements after validating all match counts")
  func batchAppliesValidatedReplacements() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    try files.write("let value = 1\nprint(value)\n", to: "main.swift")

    let result = try StringReplaceBatch.apply([
      HSRTextReplacement(path: "main.swift", find: "value", replace: "answer", expectedOccurrences: 2),
      HSRTextReplacement(path: "main.swift", find: "1", replace: "42"),
    ], in: files)

    #expect(result == [HSRReplacementResult(path: "main.swift", replacements: 3)])
    #expect(try files.read("main.swift") == "let answer = 42\nprint(answer)\n")
  }

  @Test("rejects paths outside the selected folder")
  func rejectsPathEscape() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)

    for name in ["../outside.txt", "../../missing/parent/file", String(repeating: "../", count: 100) + "missing"] {
      #expect(throws: HSRFileError.outsideFolder(name)) { try files.write("no", to: name) }
    }
    let link = folder.appending(path: "dangling")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appending(path: "missing"))
    #expect(throws: HSRFileError.self) { try files.write("no", to: "dangling/file") }
    try files.write("ok", to: "new/folder/file")
    #expect(try files.read("new/folder/file") == "ok")
  }

  @Test("search and find compute exact matching totals")
  func searchAndFindUseExactTotals() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    try files.write("first context\nneedle first\nneedle second\nafter\n", to: "Sources/First.swift")
    try files.write("NEEDLE\n", to: "Sources/Second.swift")
    try files.write("needle outside filter\n", to: "Sources/Notes.txt")

    let result = try files.search("needle").in("Sources").glob("*.swift").context(1).limit(2).run()
    #expect(result.total == 3)
    #expect(result.truncated)
    #expect(result.matches.map(\.path) == ["Sources/First.swift", "Sources/First.swift"])
    #expect(result.matches.map(\.line) == [2, 3])
    #expect(result.matches[0].before == ["first context"])
    #expect(result.matches[0].after == ["needle second"])

    let filesOnly = try files.search("needle").in("Sources").glob("*.swift").filesOnly().run()
    #expect(filesOnly.total == 2)
    #expect(filesOnly.matches.map(\.path) == ["Sources/First.swift", "Sources/Second.swift"])
    #expect(filesOnly.matches.map(\.line) == [2, 1])

    let regex = try files.search("^NEEDLE$").in("Sources").glob("Second.swift").regex().caseSensitive(true).run()
    #expect(regex.total == 1)
    #expect(regex.matches.first?.line == 1)
    #expect(try files.find("*.swift", in: "Sources") == ["Sources/First.swift", "Sources/Second.swift"])
    #expect(try files.find("**/*.swift", in: "Sources") == ["Sources/First.swift", "Sources/Second.swift"])
  }

  @Test("search reads lines as before and skips binary and invalid files")
  func searchLinesAndSkippedFiles() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    // A byte order mark, CRLF line ends and no final newline.
    try Data([0xEF, 0xBB, 0xBF] + Array("TODO one\r\nplain\r\nfixme: two\r\nTo\ndo".utf8))
      .write(to: folder.appending(path: "Notes.txt"))
    try Data(Array("TODO binary\n".utf8) + [0, 1, 2]).write(to: folder.appending(path: "Binary.bin"))
    try Data(Array("TODO invalid\n".utf8) + [0xFF, 0xFE]).write(to: folder.appending(path: "Invalid.txt"))
    try files.write("café TODO\n", to: "Accent.txt")

    let literal = try files.search("todo").context(1).run()
    #expect(literal.total == 2)
    #expect(literal.matches.map(\.path) == ["Accent.txt", "Notes.txt"])
    #expect(literal.matches[1].text == "TODO one")
    #expect(literal.matches[1].after == ["plain"])

    let alternatives = try files.search("TODO|fixme").regex().caseSensitive(true).run()
    #expect(alternatives.matches.map(\.line) == [1, 1, 3])

    let anchored = try files.search("^do$").regex().run()
    #expect(anchored.matches.map(\.line) == [5])

    // A literal across a line end is on no line.
    #expect(try files.search("To\ndo").run().total == 0)
    #expect(try files.search("é").caseSensitive(true).run().matches.map(\.path) == ["Accent.txt"])
  }

  @Test("a folder and a file that cannot be read are named, and the rest is searched")
  func unreadableItemsAreNamed() throws {
    let folder = try temporaryFolder()
    let locked = folder.appending(path: "Locked")
    let closed = folder.appending(path: "Closed.txt")
    func allow(_ permissions: Int, _ item: URL) throws {
      try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: item.path)
    }
    defer {
      do {
        try allow(0o700, locked)
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    try files.write("needle\n", to: "Open.txt")
    try files.write("needle\n", to: "Closed.txt")
    try files.write("needle\n", to: "Locked/Hidden.txt")
    try allow(0o300, locked)
    try allow(0o000, closed)
    // An administrator reads every file, whatever its permissions say.
    let readsEverything = FileManager.default.isReadableFile(atPath: closed.path)
    try #require(!readsEverything || getuid() == 0)

    let found = try files.search("needle").run()
    if readsEverything {
      #expect(found.total == 3)
      #expect(found.unsearched.isEmpty)
    } else {
      #expect(found.matches.map(\.path) == ["Open.txt"])
      #expect(found.unsearched.unreadable == ["Locked/: Permission denied", "Closed.txt: Permission denied"])
      #expect(found.description.contains("Not searched, could not be read: Locked/: Permission denied"))
      #expect(try files.find("*.txt") == ["Closed.txt", "Open.txt"])
      #expect(throws: (any Error).self) { try files.search("needle").in("Locked").run() }
    }
  }

  @Test("files whose content is not on this disk are counted")
  func placeholdersAreCounted() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    let files = HSRFileSystem(root: folder)
    try files.write("needle\n", to: "Here.txt")
    try files.write("", to: "Placeholder.txt")
    let placeholder = try FileHandle(forWritingTo: folder.appending(path: "Placeholder.txt"))
    try placeholder.truncate(atOffset: 1 << 20)
    try placeholder.close()

    let found = try files.search("needle").run()
    #expect(found.total == 1)
    #expect(found.unsearched.notOnDisk == 1)
    #expect(found.unsearched.unreadable.isEmpty)
  }

  @Test("a search out of time says which folders and how many files it did not get to")
  func timeLimit() throws {
    let folder = try temporaryFolder()
    defer {
      do {
        try FileManager.default.removeItem(at: folder)
      } catch {
        Issue.record("could not remove \(folder.path): \(error)")
      }
    }
    var files = HSRFileSystem(root: folder)
    try files.write("needle\n", to: "Top.txt")
    try files.write("needle\n", to: "A/Inside.txt")
    try files.write("needle\n", to: "B/Deep/Inside.txt")

    files.searchTime = HSRSearchTime(listing: .zero, whole: .seconds(60))
    let topOnly = try files.search("needle").run()
    #expect(topOnly.matches.map(\.path) == ["Top.txt"])
    #expect(topOnly.unsearched.notListed == ["A/", "B/"])
    #expect(topOnly.description.contains("Not searched, out of time: A/, B/"))
    // Names alone cannot say that some are missing, so `find` has no limit.
    #expect(try files.find("*.txt").count == 3)

    files.searchTime = HSRSearchTime(listing: .seconds(60), whole: .zero)
    let nothingRead = try files.search("needle").run()
    #expect(nothingRead.total == 0)
    #expect(nothingRead.unsearched.notReached == 3)
    #expect(!nothingRead.unsearched.isEmpty)
  }

  private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "harmony-hsr-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }
}
