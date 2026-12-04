import AlightUIInternalUI
import Foundation
import CoreGraphics
import SwiftUI

/// A saved account's avatar is read only from its existing local file
/// cache. Never use the active account's transport to fetch another photo.
struct SavedAccountPicture: View {
  let subject: String
  let name: String
  let base: URL
  @State private var image: CGImage?

  private static func key(_ subject: String, _ base: URL) -> String {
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
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else {
        AlightAccountAvatar(name: name, size: 40)
      }
    }
    .frame(width: 40, height: 40)
    .clipShape(Circle())
    .accessibilityHidden(true)
    .task(id: Self.key(subject, base)) {
      image = nil
      guard let parts = UserDefaults.standard.stringArray(forKey: Self.key(subject, base)), parts.count == 2,
            !parts[0].isEmpty, !parts[0].contains("/"), parts[0] != "..", UUID(uuidString: parts[1]) != nil else { return }
      let url = URL.cachesDirectory.appending(path: "\(AppModel.localDataFolder)/\(parts[0])/files/\(parts[1])")
      let picture = await Self.read(url)
      if !Task.isCancelled { image = picture }
    }
  }

  @concurrent private static func read(_ url: URL) async -> CGImage? {
    do {
      let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
      return await AttachmentImageDecoder.image(from: bytes, maxPixels: 120)
    } catch {
      // iOS may evict cached downloads at any time.
      return nil
    }
  }
}
