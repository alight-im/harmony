// `harmony-gateway login codex [id]`: signs a ChatGPT account in through the
// browser, as the Codex CLI does, and stores its tokens as a codex key.
#ifndef HARMONY_GATEWAY_LOGIN_H
#define HARMONY_GATEWAY_LOGIN_H

#include <string>

namespace gateway {

int login_codex(const std::string &config_path, const std::string &key_id);

}  // namespace gateway

#endif
