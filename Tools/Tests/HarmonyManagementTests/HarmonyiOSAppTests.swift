import Foundation
import KwiftBundle
import KwiftBundleApple
import Testing

@testable import HarmonyManagement

@Suite struct HarmonyiOSAppTests {
  private let version: AppVersion = {
    var version = AppVersion()
    version.version = "26.12.3"
    version.build = "202612201530"
    return version
  }()

  private func info() throws -> [String: PropertyListValue] {
    let plist = try AppleInfoPlist(
      app: HarmonyiOSApp.description(version: version), platform: .iOS, options: HarmonyiOSApp.appleOptions
    ).value()
    guard case .dictionary(let info) = plist else {
      Issue.record("Info.plist is not a dictionary")
      return [:]
    }
    return info
  }

  @Test func infoPlistNamesTheAppAndItsVersion() throws {
    let info = try info()
    #expect(info["CFBundleIdentifier"] == .string("im.alight.harmony"))
    #expect(info["CFBundleExecutable"] == .string("HarmonyiOS"))
    #expect(info["CFBundleName"] == .string("HarmonyiOS"))
    #expect(info["CFBundleDisplayName"] == .string("Harmony"))
    #expect(info["CFBundleShortVersionString"] == .string("26.12.3"))
    #expect(info["CFBundleVersion"] == .string("202612201530"))
    #expect(info["MinimumOSVersion"] == .string("27.0"))
    #expect(info["UIDeviceFamily"] == .array([.integer(1), .integer(2)]))
    #expect(info["UISupportedInterfaceOrientations"] == .array([.string("UIInterfaceOrientationPortrait")]))
  }

  @Test func infoPlistCarriesSignInReturnAndEveryUsageDescription() throws {
    let info = try info()
    guard case .array(let types)? = info["CFBundleURLTypes"], case .dictionary(let type)? = types.first else {
      Issue.record("no URL types")
      return
    }
    #expect(type["CFBundleURLSchemes"] == .array([.string("alight.im.alight.harmony")]))
    for key in [
      "NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription",
      "NSPhotoLibraryAddUsageDescription", "NSSpeechRecognitionUsageDescription",
    ] {
      #expect(info[key] != nil, "missing \(key)")
    }
  }

  @Test func entitlementsListTheAppsKeychainGroupFirst() {
    #expect(
      HarmonyiOSApp.entitlements
        == .dictionary([
          "keychain-access-groups": .array([.string("F3U5976KWH.im.alight.harmony"), .string("F3U5976KWH.im.alight.account")])
        ]))
  }

  @Test func ipaNameCarriesVersionAndBuild() {
    #expect(IOSTarget.ipaName(version: "26.12.3", build: "202612201530") == "HarmonyiOS-26.12.3-b202612201530-unsigned.ipa")
  }
}
