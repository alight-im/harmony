import AlightUIInternalUI
import Foundation
import CoreGraphics
import SwiftUI
import Logging

/// A saved account's avatar is read only from its existing local file
/// cache. Never use the active account's transport to fetch another photo.
struct SavedAccountPicture: View {
  let subject: String
  let name: String
  let base: URL
  @Environment(SavedAccountPictures.self) private var pictures

  fileprivate static func key(_ subject: String, _ base: URL) -> String {
    "avatar." + RememberedUser.fingerprint(base.absoluteString + "|" + subject).base64EncodedString()
  }

  static func remember(_ file: String?, for user: HarmonyUser) {
    let key = key(user.request.subject, user.request.base)
    guard let file, UUID(uuidString: file) != nil else {
      UserDefaults.standard.removeObject(forKey: key)
      return
    }
    UserDefaults.standard.set([user.id, file], forKey: key)
  }

  var body: some View {
    Group {
      if let image = pictures.image(for: subject, base: base) {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        AlightAccountAvatar(name: name, size: 40)
      }
    }
    .frame(width: 40, height: 40)
    .clipShape(Circle())
    .accessibilityHidden(true)
  }
}

/// One decoded thumbnail per saved account in this window. A server change
/// or removal immediately evicts entries outside the current account list.
@MainActor @Observable
final class SavedAccountPictures {
  private var thumbnails: [String: (url: URL, image: CGImage)] = [:]

  func image(for subject: String, base: URL) -> CGImage? {
    thumbnails[SavedAccountPicture.key(subject, base)]?.image
  }

  func prepare(subjects: [String], base: URL) async {
    var files: [String: URL] = [:]
    for subject in subjects {
      let key = SavedAccountPicture.key(subject, base)
      guard let parts = UserDefaults.standard.stringArray(forKey: key), parts.count == 2,
            !parts[0].isEmpty, !parts[0].contains("/"), parts[0] != "..", UUID(uuidString: parts[1]) != nil else { continue }
      files[key] = URL.cachesDirectory.appending(path: "\(AppModel.localDataFolder)/\(parts[0])/files/\(parts[1])")
    }
    guard !Task.isCancelled else { return }
    thumbnails = thumbnails.filter { files[$0.key] == $0.value.url }
    for (key, url) in files where thumbnails[key] == nil {
      guard !Task.isCancelled else { return }
      if let picture = await Self.read(url), !Task.isCancelled { thumbnails[key] = (url, picture) }
    }
  }

  @concurrent private static func read(_ url: URL) async -> CGImage? {
    do {
      let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
      return await AttachmentImageDecoder.image(from: bytes, maxPixels: 120)
    } catch CocoaError.fileReadNoSuchFile {
      // iOS may evict cached downloads at any time.
      return nil
    } catch {
      Logger(label: "harmony.account-picture").warning("cached account picture not read", metadata: ["error": "\(error)"])
      return nil
    }
  }
}
