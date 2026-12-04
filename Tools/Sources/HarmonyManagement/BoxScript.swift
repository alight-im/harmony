import Foundation

/// The commands `harmony` runs on the box: a fixed set, each built from typed
/// arguments that are quoted, never from a string a caller supplies
/// (Harmony CLI spec, Server). The Lightsail box they were written for no
/// longer exists.
public struct BoxScript: Sendable, Equatable {
  /// What the script does, for messages.
  public var name: String
  /// The shell text sent to the box.
  public var text: String

  /// Where Harmony lives on the box.
  static let home = "/opt/harmony"
  static let environmentFile = "/etc/harmony/harmonyd.env"

  /// harmonyd's state, one `key=value` line each (``BoxStatus``).
  public static let status = BoxScript(name: "status", text: """
    echo "active=$(systemctl is-active harmonyd)"; \
    echo "since=$(systemctl show harmonyd -p ActiveEnterTimestamp --value)"; \
    echo "pid=$(systemctl show harmonyd -p MainPID --value)"; \
    echo "binary=$(stat -c %Y \(home)/harmonyd)"; \
    echo "previous=$(test -f \(home)/previous/harmonyd && stat -c %Y \(home)/previous/harmonyd || echo none)"; \
    free -m | awk '/^Mem:/ {print "memory_total=" $2; print "memory_available=" $7}'; \
    df -BG --output=size,avail / | awk 'NR==2 {gsub("G",""); print "disk_total=" $1; print "disk_available=" $2}'
    """)

  /// The harmonyd journal since `since` (a journalctl time such as `-10min`),
  /// the lines holding `grep` when given, at most `lines` of them.
  public static func logs(since: String, grep: String?, lines: Int) -> BoxScript {
    var text = "journalctl -u harmonyd --no-pager --since \(quoted(since))"
    if let grep { text += " | grep -iF -- \(quoted(grep))" }
    text += " | tail -n \(max(1, min(lines, 20_000)))"
    return BoxScript(name: "logs", text: text)
  }

  public static let restart = BoxScript(name: "restart", text: "systemctl restart harmonyd")
  public static let stop = BoxScript(name: "stop", text: "systemctl stop harmonyd")
  public static let start = BoxScript(name: "start", text: "systemctl start harmonyd")

  /// Installs the gzipped tar of `harmonyd` and its bundles read from
  /// standard input: unpacks it into `staging`, keeps the running binary in
  /// `previous`, swaps the new one in and restarts.
  public static let install = BoxScript(name: "install", text: """
    set -e; cd \(home); rm -rf staging; mkdir -p staging previous; \
    tar -xzf - -C staging; strip staging/harmonyd; \
    rm -rf previous; mkdir previous; cp -a harmonyd previous/; for b in *.bundle; do test -e "$b" && cp -a "$b" previous/; done; \
    tar -C staging -cf - . | tar -xf -; chown -R root:root harmonyd *.bundle; \
    systemctl restart harmonyd
    """)

  /// Puts `previous` back and restarts.
  public static let rollback = BoxScript(name: "rollback", text: """
    set -e; cd \(home); test -f previous/harmonyd; \
    tar -C previous -cf - . | tar -xf -; chown -R root:root harmonyd *.bundle; \
    systemctl restart harmonyd
    """)

  /// Whether harmonyd is active and has said it listens, since `since`.
  public static func health(since: String) -> BoxScript {
    BoxScript(name: "health", text: """
      echo "active=$(systemctl is-active harmonyd)"; \
      echo "listening=$(journalctl -u harmonyd --no-pager --since \(quoted(since)) | grep -c 'Server started and listening')"; \
      echo "errors=$(journalctl -u harmonyd --no-pager --since \(quoted(since)) -p err | grep -vc '^-- ')"
      """)
  }

  /// The variable names in the env file; never their values.
  public static let environmentNames = BoxScript(
    name: "env list", text: "cut -d= -f1 \(environmentFile) | grep -v '^#' | grep -v '^$'")

  /// Sets `variable` to the value read from standard input (one line),
  /// replacing an earlier line for it. The value never appears in the
  /// command text.
  public static func setEnvironment(_ variable: String) throws -> BoxScript {
    try checkName(variable)
    return BoxScript(name: "env set \(variable)", text: """
      set -e; read -r value; f=\(environmentFile); t=$(mktemp); \
      grep -v '^\(variable)=' "$f" > "$t" || true; printf '%s=%s\\n' \(variable) "$value" >> "$t"; \
      chmod 600 "$t"; mv "$t" "$f"
      """)
  }

  /// Removes `variable` from the env file.
  public static func unsetEnvironment(_ variable: String) throws -> BoxScript {
    try checkName(variable)
    return BoxScript(name: "env unset \(variable)", text: """
      set -e; f=\(environmentFile); t=$(mktemp); grep -v '^\(variable)=' "$f" > "$t" || true; chmod 600 "$t"; mv "$t" "$f"
      """)
  }

  /// Where harmonyd keeps its data and files on the box (its systemd unit's
  /// `HARMONY_DATA_DIRECTORY` and `HARMONY_FILES_DIRECTORY`).
  public static let dataDirectory = "/var/lib/harmony/data"
  public static let filesDirectory = "/var/lib/harmony/data/files"

  /// Stores standard input as `path` (under harmonyd's data directory),
  /// whole or not at all, owned by harmonyd's user.
  public static func store(at path: String) throws -> BoxScript {
    guard path.hasPrefix(dataDirectory + "/"), !path.contains(".."), !path.contains("'") else {
      throw BoxScriptError.invalidPath(path)
    }
    let quotedPath = quoted(path)
    return BoxScript(name: "store \(path)", text: """
      set -e; f=\(quotedPath); mkdir -p "$(dirname "$f")"; cat > "$f.incoming"; mv "$f.incoming" "$f"; \
      chown harmony:harmony "$f" "$(dirname "$f")"
      """)
  }

  /// Takes back the publication of the App `app` (`harmony app
  /// unpublish`): its description in `<data>/apps/`, which harmonyd reads
  /// to publish it. harmonyd then drops it from the catalog and from every
  /// account that has it built in.
  public static func unpublishApp(_ app: String) throws -> BoxScript {
    guard app.wholeMatch(of: #/[a-z0-9][a-z0-9.-]*/#) != nil else { throw BoxScriptError.invalidAppID(app) }
    return BoxScript(name: "unpublish \(app)", text: """
      set -e; f=\(quoted("\(dataDirectory)/apps/\(app).app")); \
      if [ -e "$f" ]; then rm "$f"; echo "unpublished \(app)"; else echo "\(app) is not published"; fi
      """)
  }

  /// Prints the published description of the App `app` (`<data>/apps/<app>.app`)
  /// as base64 on one line, so its Kten bytes survive the text channel.
  public static func readAppDescription(_ app: String) throws -> BoxScript {
    guard app.wholeMatch(of: #/[a-z0-9][a-z0-9.-]*/#) != nil else { throw BoxScriptError.invalidAppID(app) }
    return BoxScript(name: "read \(app) description", text: """
      set -e; base64 -w0 \(quoted("\(dataDirectory)/apps/\(app).app"))
      """)
  }

  /// `text` in single quotes, safe as one shell word.
  static func quoted(_ text: String) -> String {
    "'" + text.replacing("'", with: "'\\''") + "'"
  }

  /// An environment variable name: letters, digits and underscores, not
  /// starting with a digit.
  static func checkName(_ name: String) throws {
    guard name.wholeMatch(of: #/[A-Z_][A-Z0-9_]*/#) != nil else { throw BoxScriptError.invalidName(name) }
  }
}

/// A box script that could not be made.
public enum BoxScriptError: Error, LocalizedError, Equatable {
  case invalidName(String)
  case invalidPath(String)
  case invalidAppID(String)

  public var errorDescription: String? {
    switch self {
    case .invalidPath(let path): "\(path) is not a path inside harmonyd's data directory."
    case .invalidName(let name): "\(name) is not an environment variable name (A–Z, 0–9 and _)."
    case .invalidAppID(let app): "\(app) is not an App id (a–z, 0–9, dots and dashes)."
    }
  }
}
