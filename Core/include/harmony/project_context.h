#ifndef HARMONY_PROJECT_CONTEXT_H
#define HARMONY_PROJECT_CONTEXT_H

// What a Work chat learns about the projects it touches, read on whichever
// machine runs its tools: a project's AGENTS.md, and the skills it keeps in
// .harmony/skills/<name>/SKILL.md.

#include <string>

#include "harmony/message.h"

namespace harmony {

// While alive, this thread's turn belongs to `conversation`, working in
// `folder`. Projects whose AGENTS.md the chat has seen are remembered per
// conversation, so each is shown once.
class ProjectScope {
public:
    ProjectScope(std::string conversation, std::string folder);
    ~ProjectScope();
    ProjectScope(const ProjectScope &) = delete;
    ProjectScope &operator=(const ProjectScope &) = delete;
};

// The main project's AGENTS.md and skills, for the system prompt. Empty when
// the folder has neither.
std::string project_preamble(const std::string &folder);

// When `call` reached into another project with an AGENTS.md the chat has not
// seen, that file, to append to the call's result. Empty otherwise.
std::string project_notes(const ToolCall &call);

// The machine side, as JSON text: the skills in a project, and the nearest
// AGENTS.md at or above a path.
std::string local_list_skills(const std::string &project);
std::string local_find_agents(const std::string &path);

}  // namespace harmony

#endif
