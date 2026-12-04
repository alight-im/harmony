import Foundation
import Observation

/// This account's choices of computers and folders on the current device.
/// Paths and machine identifiers are private to the verified Harmony owner.
@MainActor
@Observable
final class WorkLocations {
  private let defaults: UserDefaults
  private let owner: String

  var device: String? {
    didSet { defaults.set(device, forKey: "work.device.\(owner)") }
  }
  var folder: String? {
    didSet { defaults.set(folder, forKey: "work.folder.\(owner)") }
  }
  var hiddenMachines: Set<String> {
    didSet { defaults.set(Array(hiddenMachines), forKey: "work.list.hiddenMachines.\(owner)") }
  }
  var hiddenFolders: Set<String> {
    didSet { defaults.set(Array(hiddenFolders), forKey: "work.list.hiddenFolders.\(owner)") }
  }

  init(owner: String, defaults: UserDefaults = .standard) {
    self.owner = owner
    self.defaults = defaults
    device = defaults.string(forKey: "work.device.\(owner)")
    folder = defaults.string(forKey: "work.folder.\(owner)")
    hiddenMachines = Set(defaults.stringArray(forKey: "work.list.hiddenMachines.\(owner)") ?? [])
    hiddenFolders = Set(defaults.stringArray(forKey: "work.list.hiddenFolders.\(owner)") ?? [])
  }
}
