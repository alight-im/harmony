HSRSwift: build, run and test Swift packages in the Work folder. Load `HSRSwift.build` or `HSRSwift.test`, then `import HSRSwift`.

Build, run and test take request values with options set in any order. For example:

```swift
let result = try HSRSwift.build(
  HSRSwift.Build().package("Sources/Widget").product("widget")
    .toolchain(.swiftly("6.4.2")).sdk("x86_64-swift-linux-musl"))
```

The package path is relative to the Work folder (`"."` by default). Omit the toolchain to use the first `swift` on the computer's login `PATH`; choose `.swiftly("version")` or `.xcode("version")` to select one. `HSRSwift.toolchains()` lists installed toolchains and `HSRSwift.sdks()` lists SDKs. A build, run or test returns an `HSRCommandResult`: `exitCode`, `output`, and `succeeded`. `Show(result)` shows its output and exit code. `HSRSwift.describe` and `HSRSwift.showDependencies` list targets and dependencies.
