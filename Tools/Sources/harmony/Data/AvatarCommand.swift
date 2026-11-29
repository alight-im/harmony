import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony avatar set|remove`: the account's own picture, as the apps'
/// profile sheet sets it (docs/CLI.md; docs/DATA.md, Library and settings).
struct AvatarCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "avatar",
    abstract: "Set or remove the account's picture.",
    discussion: "Read it with `harmony get preferences`.",
    subcommands: [SetPicture.self, Remove.self]
  )

  struct SetPicture: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "set", abstract: "Store an image file and make it the account's picture.")

    @Argument(help: "The image file: JPEG, PNG, HEIC or any format the apps decode.", completion: .file())
    var image: String

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      let data = try Data(contentsOf: URL(filePath: image))
      let server = try connection.resolve()
      let file = UUID().uuidString.lowercased()
      let cache = FileManager.default.temporaryDirectory
        .appending(path: "harmony-cli-files-\(file)", directoryHint: .isDirectory)
      let credentials = server.credentials
      let transfer = FileTransfer(
        base: FileTransfer.base(forSyncHost: server.host), credentials: { credentials }, directory: cache)
      _ = try await transfer.upload(data, file: file)
      try await server.connect { try await AvatarCommand.save(file, on: $0) }
      print("avatar \(file)")
    }
  }

  struct Remove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "remove", abstract: "Show the account's initials instead of a picture.")

    @OptionGroup var connection: AccountConnectionOptions

    func run() async throws {
      try await connection.resolve().connect { try await AvatarCommand.save("", on: $0) }
      print("avatar removed")
    }
  }

  /// Saves the account's preferences as they are, with `avatar` (empty
  /// removes the picture).
  static func save(_ avatar: String, on connection: HarmonyConnection) async throws {
    let current = try await connection.preferences().synced()
    var save = PreferencesSave(keeping: current, at: Int64(Date().timeIntervalSince1970 * 1000))
    save.avatar = avatar
    try await connection.savePreferences(save)
  }
}
