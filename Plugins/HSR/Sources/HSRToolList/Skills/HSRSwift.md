HSRSwift: build, run and test Swift packages in the Work folder. Load `HSRSwift.build` or `HSRSwift.test`, then `import HSRSwift`.

Each call takes the package's path relative to the Work folder (`"."` for the folder itself) and returns an `HSRCommandResult`: `exitCode`, `output`, and `succeeded`. `Show(result)` shows its output and exit code, so you see the compiler's errors. `HSRSwift.describe` and `HSRSwift.showDependencies` tell you the package's targets and dependencies before you build.
