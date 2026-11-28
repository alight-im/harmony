import Foundation
import HarmonyHSR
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
        HSRTextReplacement(path: "First.swift", find: "1", replaceWith: "10"),
        HSRTextReplacement(path: "Second.swift", find: "missing", replaceWith: "3"),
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
      HSRTextReplacement(path: "main.swift", find: "value", replaceWith: "answer", expectedOccurrences: 2),
      HSRTextReplacement(path: "main.swift", find: "1", replaceWith: "42"),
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

    #expect(throws: HSRFileError.outsideFolder("../outside.txt")) {
      try files.write("no", to: "../outside.txt")
    }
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

    let result = try files.search("needle", in: "Sources", glob: ["*.swift"], context: 1, maxResults: 2)
    #expect(result.total == 3)
    #expect(result.truncated)
    #expect(result.matches.map(\.path) == ["Sources/First.swift", "Sources/First.swift"])
    #expect(result.matches.map(\.line) == [2, 3])
    #expect(result.matches[0].before == ["first context"])
    #expect(result.matches[0].after == ["needle second"])

    let filesOnly = try files.search("needle", in: "Sources", glob: ["*.swift"], filesOnly: true)
    #expect(filesOnly.total == 2)
    #expect(filesOnly.matches.map(\.path) == ["Sources/First.swift", "Sources/Second.swift"])
    #expect(filesOnly.matches.map(\.line) == [2, 1])

    let regex = try files.search("^NEEDLE$", in: "Sources", glob: ["Second.swift"], regex: true, caseSensitive: true)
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

    let literal = try files.search("todo", context: 1)
    #expect(literal.total == 2)
    #expect(literal.matches.map(\.path) == ["Accent.txt", "Notes.txt"])
    #expect(literal.matches[1].text == "TODO one")
    #expect(literal.matches[1].after == ["plain"])

    let alternatives = try files.search("TODO|fixme", regex: true, caseSensitive: true)
    #expect(alternatives.matches.map(\.line) == [1, 1, 3])

    let anchored = try files.search("^do$", regex: true)
    #expect(anchored.matches.map(\.line) == [5])

    // A literal across a line end is on no line.
    #expect(try files.search("To\ndo").total == 0)
    #expect(try files.search("é", caseSensitive: true).matches.map(\.path) == ["Accent.txt"])
  }

  private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "harmony-hsr-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }
}
