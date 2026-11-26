// The tools an agent reads, searches and edits files with. The edit tools
// follow what each model family is trained on: a model whose name contains
// "gpt" gets only Codex's freeform `apply_patch`, every other model gets
// `edit_file` and `write_file`, shaped like Claude Code's Edit, MultiEdit and
// Write, and `grep` is shaped like Claude Code's Grep. The work happens in the core; a
// turn routed to a computer only asks it to read, write or delete a whole file,
// run a command, or search with the ripgrep crates its Tunnel host links.
#ifndef HARMONY_FILE_TOOLS_H
#define HARMONY_FILE_TOOLS_H

#include <optional>
#include <string>
#include <vector>

#include "harmony/gateway.h"
#include "harmony/message.h"

namespace harmony {

enum class EditStyle { Replace, Patch };

EditStyle edit_style_for(const std::string &model);

std::vector<ToolDef> file_tools(EditStyle style);

// Runs `call` when it is a file tool.
std::optional<ToolResult> run_file_tool(const ToolCall &call);

// A path the model gave, taken from the turn's folder when it is relative.
std::string resolve_path(const std::string &path);

// What a person sees a file tool working on.
std::string file_tool_detail(const ToolCall &call);

// The file a file tool call touches, resolved, or empty.
std::string file_tool_path(const ToolCall &call);

}  // namespace harmony

#endif
