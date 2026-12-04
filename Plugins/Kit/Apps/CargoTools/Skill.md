HSRCargo: build, run and test Rust crates in the Work folder. Load `HSRCargo.build` or `HSRCargo.test`, then `import HSRCargo`.

Build, run and test take request values with options set in any order. For example:

```swift
let result = try HSRCargo.test(
  HSRCargo.Test().profile(.release).package("Tools/Indexer").toolchain("stable").filter("parser"))
```

The crate path is relative to the Work folder (`"."` by default). Omit the toolchain to use the first `cargo` on the computer's login `PATH`; a named toolchain runs through rustup. `HSRCargo.toolchains()` lists rustup toolchains and `HSRCargo.targets()` lists installed targets. Each call returns an `HSRCommandResult`: `exitCode`, `output`, and `succeeded`. `Show(result)` shows its output and exit code when a build or test fails.
