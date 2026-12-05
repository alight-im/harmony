Load `HSRAlightBuild.apps` and `import HSRAlightBuild` in Work. Use `HSRAlightBuild.apps()` to find app IDs and platforms. Each call accepts an optional `on:` computer ID for the machine that runs Alight Build.

ABS selects a ready peer from the paired pool, pins the newest installed arm64 iPhoneOS SDK and uses temporary scratch space. Alight Build verifies the returned executable and packages it in iCloud Drive. A single build prints the file path last.

```swift
let options = HSRAlightBuild.Build().platform("ios").ipa(true)
try HSRAlightBuild.build("aven", options, additionalApps: ["alight-maps"])
```

Omit `additionalApps` for one app. For multiple builds and focused tests, choose up to 32 targets in a single call. Read every result line. A failure leaves the remaining targets scheduled and sets a failing exit status.

Use `HSRAlightBuild.test(HSRAlightBuild.Test().apps(["aven"]), filter: "MembershipTests")` for focused tests on a paired ABS host. Supply app IDs, workspace-relative package paths with `.packages(paths)`, or both. Name each package once. Each gets the same filter. Use `.platform(name)` to select an app’s package and `.jobs(n)` for one to four compiler jobs. The default is two. Use `.includeGraphEdits(true)` only for reviewed changes when explicitly requested.

ABS uses the submitted Cairn revision. Use `.outpost(HSRBuildOutpost(host: host, runtime: digest))` to pin either value or both. Add `includeGraphEdits: true` inside `HSRBuildOutpost` only when explicitly asked to include reviewed changes. Choose one through four jobs with `.jobs(n)`. An iOS app needs an executable product without auxiliary programs. If selection fails, report why. Never retry by compiling locally.

Use `.release(true)` to optimize. Signing follows the manifest unless overridden with `.adHoc(true)`, `.unsigned(true)` or `.sign(identity)` and optionally `.profile(path)`. Keep signing material on the packaging computer. Never ask for an Apple ID or password.

`HSRAlightBuild.install` installs Mac apps into Applications or runs a server’s installation steps. Harmony server installation restarts harmonyd, so never request it from a harmonyd run. People install iOS apps from the IPA.
