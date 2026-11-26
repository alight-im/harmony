HSRCargo: build, run and test Rust crates in the Work folder. Load `HSRCargo.build` or `HSRCargo.test`, then `import HSRCargo`.

Each call takes the crate's path relative to the Work folder and a profile (`.debug` or `.release`), and returns an `HSRCommandResult`: `exitCode`, `output`, and `succeeded`. Print `output` when a build or test fails, so you see the compiler's errors.
