#ifndef HARMONY_AUTH_H
#define HARMONY_AUTH_H

// Where the harness gets its keys.
//
// Keys live in `~/.harmony/auth.toml`, out of the repository and out of the
// process's arguments -- a file on the machine, not a string in a build. One
// section per provider:
//
//     [openrouter]
//     key = "sk-or-..."
//
// A section may also set `base_url`, to reach an OpenAI-compatible server such
// as a local one, and `model`, the model used when a request names none.
//
// A section with no key, or a missing file, is a provider the harness cannot
// reach -- not an error. A harness with no keys at all still runs and says so on
// every turn rather than failing to start. Ported from ai-harness Auth.kira.

#include <map>
#include <string>

namespace harmony {

// The keys read from the auth file. Empty for the providers it did not name.
struct AuthKeys {
    std::string openrouter;
    std::string openai;
    std::string anthropic;
    // The Harmony Gateway: one OpenAI-compatible server in front of every
    // provider the person has signed in to, Claude and ChatGPT included.
    std::string gateway;
    // By section name: the `base_url` and `model` a section set, if any.
    std::map<std::string, std::string> base_urls;
    std::map<std::string, std::string> models;
};

// The path the harness publishes its certificate to, and a client reads from.
std::string harness_certificate_path();

// Reads the keys, or empty ones when the file is absent.
AuthKeys load_auth_keys();

// Parses the small TOML: `[section]` headers and `key = "..."` lines.
AuthKeys parse_auth_keys(const std::string &text);

// Whether any provider key was found.
bool auth_has_any_key(const AuthKeys &keys);

// A one-line description of what the harness can reach, for a person.
std::string auth_note(const AuthKeys &keys);

}  // namespace harmony

#endif
