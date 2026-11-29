// HSR script SDK: part of the HarmonyHSR module every Work script imports.
// In a script (WebAssembly) only FoundationEssentials: full Foundation brings
// ICU's tens of megabytes into every script module.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The base file capability available to every Swift script, scoped by the
/// WASI host's `/work` preopen to the selected Work folder.
public enum HSR {
  public static var files: HSRFileSystem { HSRFileSystem(root: URL(filePath: "/work")) }
}
