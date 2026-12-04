#if !os(WASI)
  import Foundation

  /// Reads the files a host-side search looks into, leaving binary ones
  /// unread past their start.
  ///
  /// A file with a NUL byte in its first ``binaryCheckBytes`` is binary and
  /// skipped, as ripgrep and git do, so a large executable costs one small
  /// read. Files are read, never mapped: a file another process truncates
  /// while it is mapped would crash the host. On Darwin and glibc the read
  /// is `stat`/`open`/`read` into one buffer of the file's size; elsewhere,
  /// Windows included, it goes through `FileHandle`.
  ///
  /// A search tells the reader which files come next (``readAhead(atPath:)``),
  /// so the system reads them from disk while the current one is searched:
  /// a tree that is not in the page cache reads several times faster.
  ///
  /// On Darwin and glibc a file with a size but no allocated blocks is not
  /// opened at all: it is a placeholder whose content is not on this disk,
  /// such as a file a sparse Cairn workspace has not downloaded (all NUL
  /// bytes until it is), and reading it could only find NULs or start a
  /// download. A file the file system compresses on Darwin has no blocks
  /// either, and is read.
  enum HSRSearchFileReader {
    /// How much of a file's start is looked at for a NUL byte.
    static let binaryCheckBytes = 8 * 1024
    /// How much of a file ``readAhead(atPath:)`` asks the system to read:
    /// all of most source files, and only the start of a large one, which
    /// may be a binary the search reads 8 KB of.
    private static let readAheadBytes = 128 * 1024

    /// Asks the system to start reading the file at `path` into its cache,
    /// without waiting, because the search reads it soon. Only a hint: a
    /// file that cannot be opened now, or a system that ignores the request,
    /// fails when the file is actually read, with that error. Does nothing
    /// for a placeholder whose content is not on this disk, and nothing
    /// outside Darwin and glibc.
    static func readAhead(atPath path: String) {
      #if canImport(Darwin) || canImport(Glibc)
        var status = stat()
        guard stat(path, &status) == 0, status.st_size > 0, !isPlaceholder(status) else { return }
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { return }
        let length = min(Int(status.st_size), readAheadBytes)
        #if canImport(Darwin)
          var advisory = radvisory(ra_offset: 0, ra_count: Int32(length))
          _ = fcntl(descriptor, F_RDADVISE, &advisory)
        #else
          _ = posix_fadvise(descriptor, 0, off_t(length), POSIX_FADV_WILLNEED)
        #endif
        _ = close(descriptor)
      #endif
    }

    /// What a search finds when it opens a file.
    enum Content {
      /// The file's bytes, which may be text.
      case bytes(Data)
      /// The file is binary, so no line of it is searched.
      case binary
      /// The file is a placeholder whose content is not on this disk.
      case notOnDisk
    }

    /// The content of the file at `path`, as far as a search reads it.
    static func content(atPath path: String) throws -> Content {
      #if canImport(Darwin) || canImport(Glibc)
        var status = stat()
        guard stat(path, &status) == 0 else { throw failure("reading the attributes of", path) }
        if isPlaceholder(status) { return .notOnDisk }
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { throw failure("opening the file", path) }
        let content: Content
        do {
          content = try readContent(of: descriptor, size: Int(status.st_size), path: path)
        } catch {
          throw HSRCleanup.error(after: error, doing: "closing the file \(path)") { try closeFile(descriptor, path) }
        }
        try closeFile(descriptor, path)
        return content
      #else
        let handle = try FileHandle(forReadingFrom: URL(filePath: path))
        let content: Content
        do {
          content = try readContent(of: handle)
        } catch {
          throw HSRCleanup.error(after: error, doing: "closing the file \(path)") { try handle.close() }
        }
        try handle.close()
        return content
      #endif
    }

    #if canImport(Darwin) || canImport(Glibc)
      /// Whether `status` describes a file with a size but none of its
      /// content on this disk.
      private static func isPlaceholder(_ status: stat) -> Bool {
        guard status.st_size > 0, status.st_blocks == 0 else { return false }
        #if canImport(Darwin)
          return status.st_flags & UInt32(UF_COMPRESSED) == 0
        #else
          return true
        #endif
      }

      /// Reads the open file of `size` bytes: its start first, the rest only
      /// when the start holds no NUL byte. A file that shrank since its size
      /// was read is cut to what was read.
      private static func readContent(of descriptor: Int32, size: Int, path: String) throws -> Content {
        var data = Data(count: size)
        let readCount: Int? = try data.withUnsafeMutableBytes { buffer in
          guard let base = buffer.baseAddress else { return 0 }
          let head = min(size, binaryCheckBytes)
          var filled = try readBytes(descriptor, into: base, count: head, path: path)
          if memchr(base, 0, filled) != nil { return nil }
          if filled == head, size > head {
            filled += try readBytes(descriptor, into: base + head, count: size - head, path: path)
          }
          return filled
        }
        guard let readCount else { return .binary }
        if readCount < size { data.count = readCount }
        return .bytes(data)
      }

      /// Reads up to `count` bytes into `base`, stopping early only at the
      /// end of the file; answers how many were read.
      private static func readBytes(
        _ descriptor: Int32, into base: UnsafeMutableRawPointer, count: Int, path: String
      ) throws -> Int {
        var filled = 0
        while filled < count {
          let result = read(descriptor, base + filled, count - filled)
          if result > 0 {
            filled += result
          } else if result == 0 {
            break
          } else if errno != EINTR {
            throw failure("reading the file", path)
          }
        }
        return filled
      }

      private static func closeFile(_ descriptor: Int32, _ path: String) throws {
        guard close(descriptor) == 0 else { throw failure("closing the file", path) }
      }

      /// The failure `errno` describes, for `operation` on `path`.
      private static func failure(_ operation: String, _ path: String) -> HSRFileAccessError {
        HSRFileAccessError(operation: operation, path: path, reason: String(cString: strerror(errno)))
      }
    #else
      /// Reads the open file: its start first, the rest only when the start
      /// holds no NUL byte.
      private static func readContent(of handle: FileHandle) throws -> Content {
        var data = try handle.read(upToCount: binaryCheckBytes) ?? Data()
        if data.contains(0) { return .binary }
        if data.count == binaryCheckBytes, let rest = try handle.readToEnd() { data.append(rest) }
        return .bytes(data)
      }
    #endif
  }
#endif
