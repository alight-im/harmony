#ifndef HARMONY_MESSAGE_H
#define HARMONY_MESSAGE_H

// A conversation's content, as the harness hands it to the model and keeps it
// between turns. Ported from the AI library's `Message` / `Output` / `Input`.
//
// A message is one of three things: what the person said (User), what the model
// produced (Assistant, a list of outputs -- text, reasoning, or a tool call),
// and the results of the tools it called (Tool). A turn's history interleaves
// all three, and the whole of it is sent each turn so a follow-up means what it
// says.

#include <string>
#include <vector>

namespace harmony {

enum class Role {
    System,
    User,
    Assistant,
    Tool,
};

// One tool the model asked to run: a name and its arguments as a JSON string.
struct ToolCall {
    std::string id;
    std::string name;
    std::string input;  // JSON object, as the model produced it
};

// What running a tool produced. `failed` marks an error, and `error` then holds
// the reason; otherwise `output` holds the result.
struct ToolResult {
    std::string call_id;
    std::string name;
    std::string output;
    std::string error;
    bool failed = false;
};

// One piece of an assistant turn.
struct Output {
    enum class Kind { Text, Reason, Call } kind = Kind::Text;
    std::string text;  // Text or Reason
    std::string signature;  // Reason: the provider's proof, handed back with it
    // Reason: "responses" when it came through the Responses API, whose
    // signature only that API takes back.
    std::string origin;
    // Reason: the text is full reasoning, not a summary that cannot stand in
    // for a signed provider item when another model receives the history.
    bool full_reasoning = false;
    std::string phase;  // Text: the Responses API's "commentary" or "final_answer"
    ToolCall call;     // Call
};

// A file sent with a user message. `data` is its base64 bytes, filled in only
// while a request is built -- the store keeps the file, not the message.
struct Attachment {
    std::string id;
    std::string filename;
    std::string mime;
    long long size = 0;
    std::string data;
};

struct Message {
    Role role = Role::User;
    std::string content;               // User / System text
    std::vector<Attachment> attachments;  // User
    std::vector<Output> outputs;       // Assistant
    std::vector<ToolResult> results;   // Tool
};

inline Message user_message(std::string text) {
    Message m;
    m.role = Role::User;
    m.content = std::move(text);
    return m;
}

inline Message assistant_message(std::vector<Output> outputs) {
    Message m;
    m.role = Role::Assistant;
    m.outputs = std::move(outputs);
    return m;
}

inline Message tool_results_message(std::vector<ToolResult> results) {
    Message m;
    m.role = Role::Tool;
    m.results = std::move(results);
    return m;
}

}  // namespace harmony

#endif
