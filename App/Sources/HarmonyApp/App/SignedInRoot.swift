import HarmonyCore
import HarmonyClient
import AlightUIOutsiderUI
import KwiftDB
import SwiftUI
import Logging
#if os(iOS)
  import UIKit
  import Combine
#endif

/// The app for one signed-in account: opens its replica, runs the data layer
/// and shows the shell. The connection restarts when the server settings change.
struct SignedInRoot: View {
  let user: HarmonyUser
  @Environment(SessionManager.self) private var session
  @Environment(DeviceSettings.self) private var settings
  @Environment(\.scenePhase) private var phase
  @State private var model: AppModel?
  @State private var openFailure: String?

  private func releaseMemory(_ model: AppModel) {
    model.list.setMemoryConstrained(true)
    model.decodedImages.removeAll()
    #if os(iOS)
      MarkdownAttributedText.releaseMemory()
      SelectableText.releaseMemory()
      RecentPhotos.releaseMemory()
    #endif
    Task.detached(priority: .utility) { BlockCacheBudget.shared.discardIdleBlocks() }
    if let files = model.files { Task { await files.releaseMemory() } }
  }

  var body: some View {
    let endpoint = ServerEndpoint(settings)
    // The task owns the replica for this window. Attach it to a stable
    // container so replacing the loading view with the shell doesn't cancel it.
    ZStack {
      if let model {
        WorkspaceView(model: model, account: user.id)
          .id(ObjectIdentifier(model))
          #if os(iOS)
            .shakeToSendFeedback()
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
              #if DEBUG
                FrameTimingLog.shared.memoryWarning()
              #endif
              releaseMemory(model)
            }
            .onChange(of: phase) { _, value in
              if value == .background { releaseMemory(model) }
              if value == .active { model.list.setMemoryConstrained(false) }
            }
          #endif
          .environment(model)
          .onChange(of: model.preferences.preferences, initial: true) { _, preferences in
            guard let preferences, preferences.owner == user.id else { return }
            SavedAccountPicture.remember(preferences.avatar, for: user)
          }
          .task(id: model.preferences.avatar) {
            guard let file = model.preferences.avatar, let files = model.files else { return }
            do {
              let bytes = try await files.data(for: file)
              for size: CGFloat in [120, 288] {
                guard !Task.isCancelled else { return }
                if model.decodedImages.image(file: file, maxPixels: size) == nil,
                   let image = await AttachmentImageDecoder.image(from: bytes, maxPixels: size) {
                  model.decodedImages.insert(image, file: file, maxPixels: size)
                }
              }
            } catch is CancellationError {
              return
            } catch {
              // ProfilePicture can retry when a previously offline file becomes available.
              Logger(label: "harmony.profile-picture")
                .debug("profile picture not read ahead", metadata: ["error": "\(error)"])
              return
            }
          }
          .tint(.primary)
      } else if let openFailure {
        Text(openFailure)
          .foregroundStyle(.secondary)
          .padding()
      } else {
        LocalOpeningProgress()
      }
    }
    .task(id: endpoint) {
      #if os(iOS)
        BlockCacheBudget.shared.setLimit(bytes: 24 << 20)
      #endif
      openFailure = nil
      var recoveredCorruption = false
      do {
        while !Task.isCancelled {
          let opened = try await AppModel.open(user: user, endpoint: endpoint, session: session)
          if Task.isCancelled {
            try await opened.close()
            return
          }
          model = opened
          let corruption = await opened.run()
          // A later run of this task, or another window, opens the same
          // replica; it waits until this one is closed.
          model = nil
          try await opened.close()
          try Task.checkCancellation()
          guard let corruption else {
            openFailure = "Harmony’s local data session ended unexpectedly."
            break
          }
          guard !recoveredCorruption else {
            Logger(label: "harmony.app").error("local data failed again after recovery", metadata: ["error": "\(corruption)"])
            openFailure = "Harmony’s local data is damaged and could not be repaired. Close Harmony and open it again."
            break
          }
          // The replica is a cache: start it again and let it sync.
          recoveredCorruption = true
          try Replica.discardHarmony(in: AppModel.replicaDirectory(user: user.id))
        }
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled else { return }
        Logger(label: "harmony.app").error("local data not opened", metadata: ["error": "\(error)"])
        openFailure = "Harmony could not open its local data. Check that this device has free space, then open Harmony again."
      }
    }
  }
}
