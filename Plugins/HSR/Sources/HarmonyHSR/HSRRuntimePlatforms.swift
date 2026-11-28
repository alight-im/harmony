// Where HSR's WebAssembly runtime exists (PLUGIN_ARCHITECTURE.md, Engine).
//
// The runtime runs modules in Wasmtime, whose prebuilt C API is vendored in
// `third-party/wasmtime` for macOS (arm64, x86_64) and glibc Linux (x86_64,
// aarch64). Windows, Android and the web are meant to have it and do not
// yet, so their builds leave the runtime out of `HarmonyHSR` and say so
// instead of dropping it silently. Apple's devices other than the Mac never
// run Work scripts and leave it out by design.
#if os(macOS) || os(Linux)
  #if !canImport(CWasmtime)
    #error(
      "HSR's runtime needs Wasmtime's C API, and third-party/wasmtime has no build for this target (a musl Linux, say). Add its official c-api archive to the artifact bundle (PLUGIN_ARCHITECTURE.md, Engine)."
    )
  #endif
#elseif os(Windows) || os(Android) || os(WASI)
  #warning(
    "HSR's WebAssembly runtime is left out on this platform: third-party/wasmtime has Wasmtime's C API only for macOS and glibc Linux (PLUGIN_ARCHITECTURE.md, Engine)."
  )
#endif
