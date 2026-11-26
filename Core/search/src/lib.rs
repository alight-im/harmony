//! The grep tool's engine, built from ripgrep's own crates: `ignore` walks the
//! tree the way `rg` does (.gitignore, .ignore, file types, globs), and
//! `grep` searches and prints matches in `rg`'s format. The core and every
//! Tunnel host link it, so a search behaves the same on every computer.
//!
//! One call takes the tool's arguments as JSON, with `path` already resolved,
//! and answers JSON: `{"output": "..."}` or `{"error": "..."}`.

use std::ffi::{c_char, c_int, c_void, CStr, CString};
use std::io;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::time::SystemTime;

use grep::printer::StandardBuilder;
use grep::regex::{RegexMatcher, RegexMatcherBuilder};
use grep::searcher::{sinks, BinaryDetection, Searcher, SearcherBuilder};
use ignore::overrides::OverrideBuilder;
use ignore::types::TypesBuilder;
use ignore::WalkBuilder;
use serde_json::{json, Value};

const DEFAULT_HEAD_LIMIT: usize = 250;
// Even an unlimited search stops here, so one call cannot flood a context.
const MAX_OUTPUT_BYTES: usize = 512 * 1024;
const MAX_COLUMNS: u64 = 500;
// Searched like hidden files, except version control's own folders.
const VCS_FOLDERS: [&str; 6] = [".git", ".hg", ".svn", ".jj", ".sl", ".bzr"];

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Content,
    Files,
    Count,
}

struct Request {
    pattern: String,
    root: PathBuf,
    globs: Vec<String>,
    file_type: Option<String>,
    mode: Mode,
    before: usize,
    after: usize,
    line_numbers: bool,
    ignore_case: bool,
    multiline: bool,
    // None means no limit.
    head_limit: Option<usize>,
    offset: usize,
}

// --- Arguments, as models send them: numbers and flags sometimes as text ---

fn text(args: &Value, key: &str) -> Option<String> {
    match args.get(key)? {
        Value::String(s) if !s.trim().is_empty() => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

fn number(args: &Value, key: &str) -> Result<Option<usize>, String> {
    let value = match args.get(key) {
        None | Some(Value::Null) => return Ok(None),
        Some(value) => value,
    };
    let parsed = match value {
        Value::Number(n) => n.as_f64(),
        Value::String(s) if s.trim().is_empty() => return Ok(None),
        Value::String(s) => s.trim().parse::<f64>().ok(),
        _ => None,
    };
    match parsed {
        Some(n) if n >= 0.0 && n.fract() == 0.0 => Ok(Some(n as usize)),
        _ => Err(format!("{key} must be a whole number, 0 or more.")),
    }
}

fn flag(args: &Value, key: &str) -> Option<bool> {
    match args.get(key)? {
        Value::Bool(b) => Some(*b),
        Value::String(s) => match s.trim() {
            "true" => Some(true),
            "false" => Some(false),
            _ => None,
        },
        Value::Number(n) => Some(n.as_f64() != Some(0.0)),
        _ => None,
    }
}

// Splits a glob argument the way people write several at once: by spaces,
// and by commas outside braces, so "*.{ts,tsx}" stays one glob.
fn split_globs(glob: &str) -> Vec<String> {
    let mut globs = Vec::new();
    for word in glob.split_whitespace() {
        let mut depth = 0usize;
        let mut current = String::new();
        for c in word.chars() {
            match c {
                '{' => depth += 1,
                '}' => depth = depth.saturating_sub(1),
                ',' if depth == 0 => {
                    if !current.is_empty() {
                        globs.push(std::mem::take(&mut current));
                    }
                    continue;
                }
                _ => {}
            }
            current.push(c);
        }
        if !current.is_empty() {
            globs.push(current);
        }
    }
    globs
}

fn parse(args: &Value) -> Result<Request, String> {
    let pattern = match args.get("pattern") {
        Some(Value::String(s)) if !s.is_empty() => s.clone(),
        _ => return Err("pattern is empty.".into()),
    };
    let path = text(args, "path").unwrap_or_else(|| ".".into());
    let mut root = PathBuf::from(&path);
    if root.is_relative() {
        root = std::env::current_dir().map_err(|e| e.to_string())?.join(root);
    }
    if !root.exists() {
        return Err(format!("Path does not exist: {}", root.display()));
    }
    let mode = match text(args, "output_mode").as_deref() {
        None | Some("files_with_matches") => Mode::Files,
        Some("content") => Mode::Content,
        Some("count") => Mode::Count,
        Some(other) => {
            return Err(format!(
                "output_mode is \"{other}\"; use \"content\", \"files_with_matches\" or \"count\"."
            ))
        }
    };
    let context = number(args, "-C")?.unwrap_or(0);
    let head_limit = match number(args, "head_limit")? {
        None => Some(DEFAULT_HEAD_LIMIT),
        Some(0) => None,
        Some(n) => Some(n),
    };
    Ok(Request {
        pattern,
        root,
        globs: text(args, "glob").map(|g| split_globs(&g)).unwrap_or_default(),
        file_type: text(args, "type"),
        mode,
        before: number(args, "-B")?.unwrap_or(context),
        after: number(args, "-A")?.unwrap_or(context),
        line_numbers: flag(args, "-n").unwrap_or(true),
        ignore_case: flag(args, "-i").unwrap_or(false),
        multiline: flag(args, "multiline").unwrap_or(false),
        head_limit,
        offset: number(args, "offset")?.unwrap_or(0),
    })
}

// --- Searching -----------------------------------------------------------

fn matcher(request: &Request) -> Result<RegexMatcher, String> {
    let mut builder = RegexMatcherBuilder::new();
    // As in rg: ^ and $ match at line ends, and without multiline a pattern
    // can never match across a line.
    builder.multi_line(true).case_insensitive(request.ignore_case);
    if request.multiline {
        builder.dot_matches_new_line(true);
    } else {
        builder.line_terminator(Some(b'\n'));
    }
    builder.build(&request.pattern).map_err(|e| {
        let mut message = format!("Invalid regular expression: {e}");
        if !request.multiline && request.pattern.contains("\\n") {
            message += "\nTo match across lines, set multiline to true.";
        }
        message
    })
}

fn walker(request: &Request) -> Result<ignore::Walk, String> {
    let mut builder = WalkBuilder::new(&request.root);
    builder
        .hidden(false)
        .sort_by_file_name(|a, b| a.cmp(b))
        .filter_entry(|entry| {
            let folder = entry.file_type().is_some_and(|t| t.is_dir());
            !(folder && VCS_FOLDERS.iter().any(|name| entry.file_name() == *name))
        });
    if !request.globs.is_empty() {
        let base = if request.root.is_dir() {
            request.root.clone()
        } else {
            request.root.parent().map(Path::to_path_buf).unwrap_or_default()
        };
        let mut overrides = OverrideBuilder::new(base);
        for glob in &request.globs {
            overrides.add(glob).map_err(|e| format!("Invalid glob {glob}: {e}"))?;
        }
        builder.overrides(overrides.build().map_err(|e| e.to_string())?);
    }
    if let Some(name) = &request.file_type {
        let mut types = TypesBuilder::new();
        types.add_defaults();
        types.select(name);
        let built = types.build().map_err(|e| {
            format!("{e}. Use a ripgrep type name such as rust, cpp, swift, py, js or ts.")
        })?;
        builder.types(built);
    }
    Ok(builder.build())
}

fn searcher(request: &Request, line_numbers: bool, context: bool) -> Searcher {
    let mut builder = SearcherBuilder::new();
    builder
        .binary_detection(BinaryDetection::quit(b'\x00'))
        .line_number(line_numbers)
        .multi_line(request.multiline);
    if context {
        builder.before_context(request.before).after_context(request.after);
    }
    builder.build()
}

fn modified(path: &Path) -> SystemTime {
    path.metadata()
        .and_then(|m| m.modified())
        .unwrap_or(SystemTime::UNIX_EPOCH)
}

// Pages `items` by offset and head_limit, with a note on how to see more.
fn page(items: &[String], request: &Request, complete: bool, noun: &str) -> (String, String) {
    let start = request.offset.min(items.len());
    let end = match request.head_limit {
        Some(limit) => (start + limit).min(items.len()),
        None => items.len(),
    };
    let shown = items[start..end].join("\n");
    let mut note = String::new();
    if request.offset > 0 && start >= items.len() {
        note = format!("[offset {} is past the end; there are {} {noun}.]", request.offset, items.len());
    } else if end < items.len() || !complete {
        note = format!(
            "[Showed {noun} {}-{}. Pass offset {end} for more, or narrow the search.]",
            start + 1,
            end
        );
    }
    (shown, note)
}

fn with_note(body: String, note: String) -> String {
    match (body.is_empty(), note.is_empty()) {
        (_, true) => body,
        (true, false) => note,
        (false, false) => format!("{body}\n\n{note}"),
    }
}

fn search(request: &Request, cancelled: &dyn Fn() -> bool) -> Result<String, String> {
    let matcher = matcher(request)?;
    let walk = walker(request)?;
    let show_paths = request.root.is_dir();
    // Content stops once it has the page and one line more; files and counts
    // need every file to sort and total them.
    let wanted = request.head_limit.map(|limit| request.offset + limit + 1);

    let mut lines: Vec<String> = Vec::new();
    let mut files: Vec<(PathBuf, SystemTime)> = Vec::new();
    let mut counts: Vec<(PathBuf, u64)> = Vec::new();
    let mut bytes = 0usize;
    let mut complete = true;

    let context = request.before > 0 || request.after > 0;
    let mut content_searcher = searcher(request, request.line_numbers, true);
    let mut plain_searcher = searcher(request, true, false);
    let mut printer = StandardBuilder::new()
        .path(show_paths)
        .max_columns(Some(MAX_COLUMNS))
        .max_columns_preview(true)
        .separator_context(Some(b"--".to_vec()))
        .build_no_color(Vec::new());

    for entry in walk {
        if cancelled() {
            return Err("Stopped by the person before the search finished.".into());
        }
        let Ok(entry) = entry else { continue };
        if !entry.file_type().is_some_and(|t| t.is_file()) {
            continue;
        }
        let path = entry.path();
        match request.mode {
            Mode::Content => {
                let mut sink = printer.sink_with_path(&matcher, path);
                let searched = content_searcher.search_path(&matcher, path, &mut sink);
                let matched = searched.is_ok() && sink.has_match();
                drop(sink);
                let out = std::mem::take(printer.get_mut().get_mut());
                if !matched {
                    continue;
                }
                if context && !lines.is_empty() {
                    lines.push("--".into());
                }
                let out = String::from_utf8_lossy(&out);
                for line in out.strip_suffix('\n').unwrap_or(&out).split('\n') {
                    bytes += line.len() + 1;
                    lines.push(line.to_string());
                }
                if wanted.is_some_and(|w| lines.len() >= w) || bytes > MAX_OUTPUT_BYTES {
                    complete = false;
                    break;
                }
            }
            Mode::Files => {
                let mut found = false;
                let sink = sinks::Bytes(|_, _| {
                    found = true;
                    Ok::<bool, io::Error>(false)
                });
                if plain_searcher.search_path(&matcher, path, sink).is_ok() && found {
                    files.push((path.to_path_buf(), modified(path)));
                }
            }
            Mode::Count => {
                let mut count = 0u64;
                let sink = sinks::Bytes(|_, _| {
                    count += 1;
                    Ok::<bool, io::Error>(true)
                });
                if plain_searcher.search_path(&matcher, path, sink).is_ok() && count > 0 {
                    counts.push((path.to_path_buf(), count));
                }
            }
        }
    }

    match request.mode {
        Mode::Content => {
            if lines.is_empty() {
                return Ok("No matches found".into());
            }
            if bytes > MAX_OUTPUT_BYTES && request.head_limit.is_none() {
                lines.push(format!(
                    "[Stopped after {} KB of matches; narrow the pattern, path, glob or type.]",
                    MAX_OUTPUT_BYTES / 1024
                ));
                return Ok(lines.join("\n"));
            }
            let (body, note) = page(&lines, request, complete, "lines");
            Ok(with_note(body, note))
        }
        Mode::Files => {
            if files.is_empty() {
                return Ok("No files found".into());
            }
            // Most recently changed first, as the files worked on lately
            // are usually the ones wanted.
            files.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            let paths: Vec<String> = files.iter().map(|f| f.0.display().to_string()).collect();
            let total = paths.len();
            let (body, note) = page(&paths, request, true, "files");
            let header = format!("Found {total} file{}", if total == 1 { "" } else { "s" });
            Ok(with_note(format!("{header}\n{body}"), note))
        }
        Mode::Count => {
            if counts.is_empty() {
                return Ok("No matches found".into());
            }
            let total: u64 = counts.iter().map(|c| c.1).sum();
            let rows: Vec<String> =
                counts.iter().map(|(path, n)| format!("{}:{n}", path.display())).collect();
            let (body, note) = page(&rows, request, true, "files");
            let summary = format!(
                "Found {total} total occurrence{} across {} file{}.",
                if total == 1 { "" } else { "s" },
                rows.len(),
                if rows.len() == 1 { "" } else { "s" }
            );
            Ok(with_note(format!("{body}\n\n{summary}"), note))
        }
    }
}

fn answer(request: &str, cancelled: &dyn Fn() -> bool) -> Value {
    let args: Value = match serde_json::from_str(request) {
        Ok(value @ Value::Object(_)) => value,
        _ => return json!({"error": "The search arguments are not a JSON object."}),
    };
    match parse(&args).and_then(|request| search(&request, cancelled)) {
        Ok(output) => json!({ "output": output }),
        Err(error) => json!({ "error": error }),
    }
}

// --- C interface -----------------------------------------------------------

/// Runs one search. `request` is the grep tool's arguments as JSON with
/// `path` resolved. `cancelled`, when given, is asked between files with
/// `context`, on the calling thread. Free the answer with
/// `harmony_search_free`.
///
/// # Safety
/// `request` must be a valid NUL-terminated string.
#[no_mangle]
pub unsafe extern "C" fn harmony_search(
    request: *const c_char,
    cancelled: Option<extern "C" fn(*mut c_void) -> c_int>,
    context: *mut c_void,
) -> *mut c_char {
    let request = if request.is_null() {
        String::new()
    } else {
        CStr::from_ptr(request).to_string_lossy().into_owned()
    };
    let stop = || cancelled.is_some_and(|f| f(context) != 0);
    let reply = catch_unwind(AssertUnwindSafe(|| answer(&request, &stop)))
        .unwrap_or_else(|_| json!({"error": "The search failed unexpectedly."}));
    let text = reply.to_string().replace('\0', "");
    CString::new(text).unwrap_or_default().into_raw()
}

/// Frees an answer from `harmony_search`.
///
/// # Safety
/// `text` must come from `harmony_search` and be freed once.
#[no_mangle]
pub unsafe extern "C" fn harmony_search_free(text: *mut c_char) {
    if !text.is_null() {
        drop(CString::from_raw(text));
    }
}
