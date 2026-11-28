import Foundation
import HarmonyHSR
import Testing

/// Scripts importing generated AWS service modules compile end to end: the
/// module is generated from the pinned models, compiled for WebAssembly and
/// linked. Opt-in (`HARMONY_AWS_MODULE_BUILD=1`): it builds the whole
/// script package in a fresh cache, minutes and hundreds of megabytes. No
/// network; nothing calls AWS.
@Suite("AWS script modules", .enabled(if: ProcessInfo.processInfo.environment["HARMONY_AWS_MODULE_BUILD"] == "1"))
struct HSRAWSScriptModuleTests {
  @Test func scriptsImportingServiceModulesCompile() async throws {
    let cache = URL.temporaryDirectory.appending(path: "hsr-aws-modules-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do { try FileManager.default.removeItem(at: cache) } catch {
        Issue.record("could not remove \(cache.path): \(error)")
      }
    }
    let compiler = HSRScriptCompiler(cacheDirectory: cache)
    let clock = ContinuousClock()
    var start = clock.now
    try await compiler.warmUp()
    print("AWS module timing: script package base \(start.duration(to: clock.now))")
    let scripts = [
      ("HSRAWSEC2", """
        import HSRAWSEC2
        let ec2 = EC2(region: "us-east-1")
        let running = ec2.instances(filters: ["instance-state-name": ["running"]])
        let handle = ec2.instance("i-0123456789abcdef0")
        print(type(of: running), handle.id, EC2.InstanceType.t3Micro)
        """),
      ("HSRAWSS3", """
        import HSRAWSS3
        let bucket = S3().bucket("logs")
        print(type(of: bucket.objects(prefix: "2026/")))
        """),
      ("HSRAWSIAM", """
        import HSRAWSIAM
        let iam = IAM()
        print(type(of: iam.users()))
        """),
      ("HSRAWSLambda", """
        import HSRAWSLambda
        let lambda = Lambda(region: "us-east-1")
        print(type(of: lambda.functions()))
        """),
    ]
    for (module, source) in scripts {
      start = clock.now
      let bytes = try await compiler.compile(source, timeoutSeconds: 1500)
      print("AWS module timing: \(module) generated, compiled and linked in \(start.duration(to: clock.now)), script \(bytes.count) bytes")
      #expect(!bytes.isEmpty)
    }
  }
}
