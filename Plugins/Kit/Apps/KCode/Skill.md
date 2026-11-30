HSRKcode: build, run and test Swift packages with `kcode`, build the KiOS SDK, list SDKs and run `kcode doctor`. Load `HSRKcode.build` or `HSRKcode.test`, then `import HSRKcode`.

Each call takes the package's path relative to the Work folder and returns an `HSRCommandResult`: `exitCode`, `output`, and `succeeded`. Print `output` when a build or test fails, so you see the compiler's errors. The App needs `kcode` on PATH on the machine the call runs on.
