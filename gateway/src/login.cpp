#include "login.h"

#include <arpa/inet.h>
#include <curl/curl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>

#include "json.h"
#include "keys.h"

namespace gateway {
namespace {

constexpr const char *client_id = "app_EMoamEEZ73f0CkXaXp7hrann";
constexpr const char *redirect_uri = "http://localhost:1455/auth/callback";
constexpr int redirect_port = 1455;

std::array<std::uint8_t, 32> sha256(std::string_view data) {
    static constexpr std::uint32_t k[64] = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
    std::uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                          0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    std::string message(data);
    std::uint64_t bits = static_cast<std::uint64_t>(data.size()) * 8;
    message += static_cast<char>(0x80);
    while (message.size() % 64 != 56) {
        message += '\0';
    }
    for (int shift = 56; shift >= 0; shift -= 8) {
        message += static_cast<char>((bits >> shift) & 0xff);
    }
    auto rotate = [](std::uint32_t value, int count) { return (value >> count) | (value << (32 - count)); };
    for (std::size_t block = 0; block < message.size(); block += 64) {
        std::uint32_t w[64];
        for (int i = 0; i < 16; ++i) {
            const auto *p = reinterpret_cast<const std::uint8_t *>(message.data() + block + i * 4);
            w[i] = (std::uint32_t(p[0]) << 24) | (std::uint32_t(p[1]) << 16) | (std::uint32_t(p[2]) << 8) | p[3];
        }
        for (int i = 16; i < 64; ++i) {
            std::uint32_t s0 = rotate(w[i - 15], 7) ^ rotate(w[i - 15], 18) ^ (w[i - 15] >> 3);
            std::uint32_t s1 = rotate(w[i - 2], 17) ^ rotate(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }
        std::uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
        for (int i = 0; i < 64; ++i) {
            std::uint32_t t1 = hh + (rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25)) + ((e & f) ^ (~e & g)) + k[i] + w[i];
            std::uint32_t t2 = (rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
            hh = g;
            g = f;
            f = e;
            e = d + t1;
            d = c;
            c = b;
            b = a;
            a = t1 + t2;
        }
        h[0] += a; h[1] += b; h[2] += c; h[3] += d; h[4] += e; h[5] += f; h[6] += g; h[7] += hh;
    }
    std::array<std::uint8_t, 32> out{};
    for (int i = 0; i < 8; ++i) {
        for (int j = 0; j < 4; ++j) {
            out[i * 4 + j] = static_cast<std::uint8_t>(h[i] >> (24 - j * 8));
        }
    }
    return out;
}

std::string base64url(const std::uint8_t *data, std::size_t size) {
    static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    std::string out;
    std::uint32_t value = 0;
    int bits = 0;
    for (std::size_t i = 0; i < size; ++i) {
        value = (value << 8) | data[i];
        bits += 8;
        while (bits >= 6) {
            out += alphabet[(value >> (bits - 6)) & 63];
            bits -= 6;
        }
    }
    if (bits > 0) {
        out += alphabet[(value << (6 - bits)) & 63];
    }
    return out;
}

std::string random_token(std::size_t bytes) {
    std::random_device device;
    std::string raw;
    for (std::size_t i = 0; i < bytes; ++i) {
        raw += static_cast<char>(device() & 0xff);
    }
    return base64url(reinterpret_cast<const std::uint8_t *>(raw.data()), raw.size());
}

std::string escape(CURL *curl, const std::string &text) {
    char *escaped = curl_easy_escape(curl, text.c_str(), static_cast<int>(text.size()));
    std::string out = escaped ? escaped : "";
    curl_free(escaped);
    return out;
}

std::string unescape(CURL *curl, std::string_view text) {
    int length = 0;
    char *raw = curl_easy_unescape(curl, text.data(), static_cast<int>(text.size()), &length);
    std::string out = raw ? std::string(raw, static_cast<std::size_t>(length)) : "";
    curl_free(raw);
    return out;
}

std::string param(CURL *curl, std::string_view query, std::string_view name) {
    while (!query.empty()) {
        std::size_t amp = query.find('&');
        std::string_view pair = query.substr(0, amp);
        query = amp == std::string_view::npos ? std::string_view() : query.substr(amp + 1);
        if (pair.substr(0, name.size()) == name && pair.size() > name.size() && pair[name.size()] == '=') {
            return unescape(curl, pair.substr(name.size() + 1));
        }
    }
    return {};
}

// Waits for the browser's redirect and answers it; returns the query string.
std::string await_redirect() {
    int server = ::socket(AF_INET, SOCK_STREAM, 0);
    int on = 1;
    ::setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(redirect_port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (::bind(server, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) != 0 || ::listen(server, 4) != 0) {
        std::fprintf(stderr, "harmony-gateway: port %d is busy; close the Codex CLI login and retry\n", redirect_port);
        ::close(server);
        return {};
    }
    std::string query;
    while (query.empty()) {
        int client = ::accept(server, nullptr, nullptr);
        if (client < 0) {
            break;
        }
        char buffer[8192];
        ssize_t count = ::recv(client, buffer, sizeof(buffer) - 1, 0);
        std::string_view request(buffer, count > 0 ? static_cast<std::size_t>(count) : 0);
        std::string_view line = request.substr(0, request.find('\r'));
        bool callback = line.rfind("GET /auth/callback?", 0) == 0;
        if (callback) {
            std::size_t start = line.find('?') + 1;
            query = std::string(line.substr(start, line.find(' ', start) - start));
        }
        const char *reply = callback ? "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n"
                                       "<p>Signed in to Harmony Gateway. You can close this tab.</p>"
                                     : "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n";
        ::send(client, reply, std::strlen(reply), 0);
        ::close(client);
    }
    ::close(server);
    return query;
}

std::size_t collect(char *data, std::size_t size, std::size_t count, void *user) {
    static_cast<std::string *>(user)->append(data, size * count);
    return size * count;
}

}  // namespace

int login_codex(const std::string &config_path, const std::string &key_id) {
    std::string error;
    std::optional<Config> config = load_config(config_path, error);
    if (!config) {
        std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
        return 1;
    }
    curl_global_init(CURL_GLOBAL_ALL);
    CURL *curl = curl_easy_init();
    std::string verifier = random_token(32);
    auto digest = sha256(verifier);
    std::string challenge = base64url(digest.data(), digest.size());
    std::string state = random_token(16);
    std::string url = "https://auth.openai.com/oauth/authorize?response_type=code&client_id=" +
                      std::string(client_id) + "&redirect_uri=" + escape(curl, redirect_uri) +
                      "&scope=" + escape(curl, "openid profile email offline_access") +
                      "&code_challenge=" + challenge +
                      "&code_challenge_method=S256&id_token_add_organizations=true"
                      "&codex_cli_simplified_flow=true&state=" + state;
    std::printf("Open this page to sign in to ChatGPT:\n\n  %s\n\n", url.c_str());
#ifdef __APPLE__
    std::system(("open '" + url + "' >/dev/null 2>&1").c_str());
#else
    std::system(("xdg-open '" + url + "' >/dev/null 2>&1").c_str());
#endif
    std::string query = await_redirect();
    std::string code = param(curl, query, "code");
    if (code.empty() || param(curl, query, "state") != state) {
        std::fprintf(stderr, "harmony-gateway: the sign-in did not complete\n");
        curl_easy_cleanup(curl);
        return 1;
    }

    std::string body = "grant_type=authorization_code&code=" + escape(curl, code) +
                       "&redirect_uri=" + escape(curl, redirect_uri) + "&client_id=" + client_id +
                       "&code_verifier=" + verifier;
    std::string response;
    curl_slist *headers = curl_slist_append(nullptr, "Content-Type: application/x-www-form-urlencoded");
    curl_easy_setopt(curl, CURLOPT_URL, "https://auth.openai.com/oauth/token");
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDS, body.c_str());
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, collect);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response);
    curl_easy_setopt(curl, CURLOPT_TIMEOUT, 30L);
    CURLcode result = curl_easy_perform(curl);
    long status = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_slist_free_all(headers);
    curl_easy_cleanup(curl);

    simdjson::dom::parser parser;
    Element tokens;
    if (result != CURLE_OK || status != 200 || parser.parse(response).get(tokens) != simdjson::SUCCESS ||
        text(tokens, "access_token").empty()) {
        std::fprintf(stderr, "harmony-gateway: the token exchange failed (status %ld)\n", status);
        return 1;
    }
    KeyConfig key;
    key.id = key_id;
    key.secret = std::string(text(tokens, "access_token"));
    key.refresh_token = std::string(text(tokens, "refresh_token"));
    std::int64_t expires_in = integer(tokens, "expires_in", 0);
    key.expires_at = expires_in ? now_ms() + expires_in * 1000 : 0;
    key.account_id = chatgpt_account(std::string(text(tokens, "id_token")));

    ProviderConfig *codex = nullptr;
    for (ProviderConfig &provider : config->providers) {
        if (provider.spec.name == "codex") {
            codex = &provider;
        }
    }
    if (!codex) {
        config->providers.push_back(ProviderConfig{*known_provider("codex"), {}});
        codex = &config->providers.back();
    }
    bool replaced = false;
    for (KeyConfig &existing : codex->keys) {
        if (existing.id == key.id) {
            existing = key;
            replaced = true;
        }
    }
    if (!replaced) {
        codex->keys.push_back(key);
    }
    if (!save_config(*config, error)) {
        std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
        return 1;
    }
    std::printf("Signed in. Saved as codex key \"%s\"; restart the gateway to use it.\n", key.id.c_str());
    return 0;
}

}  // namespace gateway
