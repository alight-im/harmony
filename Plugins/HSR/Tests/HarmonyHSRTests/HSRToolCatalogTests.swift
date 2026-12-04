#if os(macOS) || os(Linux)
import HSRAppPackage
import Testing

@testable import HarmonyHSR

@Suite("HSR tool search")
struct HSRToolCatalogTests {
  private static func function(_ namespace: String, _ name: String, _ description: String) -> HSRScriptInterface.Function {
    HSRScriptInterface.Function(
      namespace: namespace, name: name, group: namespace, parameters: [], returns: "String", isAsync: false,
      description: description, plugin: "aws", operation: name, request: "[String: String]()")
  }

  @Test("the closest name comes first, a match in a description last")
  func order() {
    let interface = HSRScriptInterface(
      module: "HSRAWS",
      functions: [
        Self.function("AppStream", "createImage", "Imports an image from EC2 instances."),
        Self.function("EC2", "acceptReservedInstancesExchangeQuote", "Accepts a quote."),
        Self.function("EC2", "instances", "Describes instances."),
      ])
    var apps = HSRInstalledApps.Reading()
    apps.add(.success(HSRInstalledApps.Interface(app: "aws", name: "AWS", summary: "AWS", interface: interface)))
    let found = HSRToolCatalog(apps).search("ec2 instances").tools.map(\.name)
    #expect(found == ["EC2.instances", "EC2.acceptReservedInstancesExchangeQuote", "AppStream.createImage"])
  }
}
#endif
