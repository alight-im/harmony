// Files the person sends: uploads kept under the store's files directory, the
// route that serves them back, and voice notes turned into text.

#include <curl/curl.h>

#include <fstream>
#include <sstream>

#include "api_internal.h"

namespace harmony {
namespace {

const std::size_t upload_limit = 32 * 1024 * 1024;

struct Part {
    std::string name;
    std::string filename;
    std::string mime;
    std::string body;
};

std::string header_value(const std::string &headers, const std::string &key) {
    std::size_t at = headers.find(key + "=\"");
    if (at == std::string::npos) {
        return "";
    }
    at += key.size() + 2;
    std::size_t end = headers.find('"', at);
    return end == std::string::npos ? "" : headers.substr(at, end - at);
}

std::vector<Part> multipart_parts(const HttpRequest &request) {
    std::vector<Part> parts;
    std::string type = request.header("content-type");
    std::size_t at = type.find("boundary=");
    if (at == std::string::npos) {
        return parts;
    }
    std::string boundary = type.substr(at + 9);
    if (!boundary.empty() && boundary.front() == '"') {
        boundary = boundary.substr(1, boundary.find('"', 1) - 1);
    }
    boundary = boundary.substr(0, boundary.find(';'));
    std::string delimiter = "--" + boundary;
    const std::string &body = request.body;
    std::size_t cursor = body.find(delimiter);
    while (cursor != std::string::npos) {
        cursor += delimiter.size();
        if (body.compare(cursor, 2, "--") == 0) {
            break;
        }
        std::size_t head_end = body.find("\r\n\r\n", cursor);
        if (head_end == std::string::npos) {
            break;
        }
        std::string head = body.substr(cursor, head_end - cursor);
        std::size_t next = body.find("\r\n" + delimiter, head_end + 4);
        if (next == std::string::npos) {
            break;
        }
        Part part;
        part.name = header_value(head, "name");
        part.filename = header_value(head, "filename");
        std::string lowered = head;
        for (char &c : lowered) {
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        std::size_t type_at = lowered.find("content-type:");
        if (type_at != std::string::npos) {
            std::size_t line_end = head.find("\r\n", type_at);
            part.mime = head.substr(type_at + 13, line_end == std::string::npos ? std::string::npos
                                                                                : line_end - type_at - 13);
            part.mime.erase(0, part.mime.find_first_not_of(' '));
        }
        part.body = body.substr(head_end + 4, next - head_end - 4);
        parts.push_back(std::move(part));
        cursor = next + 2;
    }
    return parts;
}

const Part *find_part(const std::vector<Part> &parts, const std::string &name) {
    for (const Part &part : parts) {
        if (part.name == name) {
            return &part;
        }
    }
    return nullptr;
}

std::size_t collect(char *data, std::size_t size, std::size_t count, void *out) {
    static_cast<std::string *>(out)->append(data, size * count);
    return size * count;
}

// Sends the audio to OpenAI's transcription endpoint. Answers the text, or an
// empty string with `error` set.
std::string transcribe(const std::string &base_url, const std::string &key, const Part &audio,
                       const std::string &model, std::string &error) {
    CURL *curl = curl_easy_init();
    if (!curl) {
        error = "cannot start a request";
        return "";
    }
    curl_mime *form = curl_mime_init(curl);
    curl_mimepart *field = curl_mime_addpart(form);
    curl_mime_name(field, "model");
    curl_mime_data(field, model.c_str(), CURL_ZERO_TERMINATED);
    field = curl_mime_addpart(form);
    curl_mime_name(field, "file");
    curl_mime_data(field, audio.body.data(), audio.body.size());
    curl_mime_filename(field, audio.filename.empty() ? "voice.m4a" : audio.filename.c_str());
    curl_mime_type(field, audio.mime.empty() ? "audio/mp4" : audio.mime.c_str());

    std::string authorization = "Authorization: Bearer " + key;
    curl_slist *headers = curl_slist_append(nullptr, authorization.c_str());
    std::string response;
    std::string url = base_url + "/audio/transcriptions";
    curl_easy_setopt(curl, CURLOPT_URL, url.c_str());
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, headers);
    curl_easy_setopt(curl, CURLOPT_MIMEPOST, form);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, collect);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response);
    curl_easy_setopt(curl, CURLOPT_TIMEOUT, 120L);
    CURLcode code = curl_easy_perform(curl);
    long status = 0;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_slist_free_all(headers);
    curl_mime_free(form);
    curl_easy_cleanup(curl);

    if (code != CURLE_OK) {
        error = curl_easy_strerror(code);
        return "";
    }
    json parsed = json::parse(response, nullptr, false);
    if (status != 200 || !parsed.is_object()) {
        error = parsed.is_object() && parsed.contains("error") ? json_text(parsed["error"], "message")
                                                               : "transcription failed";
        if (error.empty()) {
            error = "transcription failed (HTTP " + std::to_string(status) + ")";
        }
        return "";
    }
    return json_text(parsed, "text");
}

// Why `size` more bytes cannot be kept, or empty when they can.
std::string storage_refusal(ApiContext &context, std::size_t size) {
    std::int64_t limit = context.accounts.storage_limit(context.user);
    if (limit < 0 || stored_bytes(context.store) + static_cast<std::int64_t>(size) <= limit) {
        return "";
    }
    return limit == 0 ? "Your plan does not include file storage."
                      : "You're out of storage. Delete some files or upgrade your plan.";
}

// Keeps an upload under the files directory and records it for the Library.
std::optional<Attachment> save_file(Store &store, const std::string &filename, const std::string &mime,
                                    const std::string &body, const std::string &conversation,
                                    const std::string &workspace) {
    Attachment attachment;
    attachment.id = store_new_id();
    attachment.filename = filename;
    attachment.mime = mime;
    attachment.size = static_cast<long long>(body.size());
    std::ofstream out(store.files_directory() + "/" + attachment.id, std::ios::binary);
    out.write(body.data(), static_cast<std::streamsize>(body.size()));
    out.close();
    if (!out) {
        return std::nullopt;
    }
    store.set_setting("file." + attachment.id,
                      Kten::object("File")
                          .set("filename", attachment.filename)
                          .set("mime", attachment.mime)
                          .set("size", static_cast<std::int64_t>(attachment.size))
                          .set("created", store_now())
                          .set("conversation", conversation)
                          .set("workspace", workspace));
    return attachment;
}

// A text's file name: its title, or else its first line, cut short.
std::string text_filename(const std::string &title, const std::string &content) {
    std::string name = title;
    if (name.empty()) {
        name = content.substr(0, content.find('\n'));
    }
    std::string clean;
    for (char c : name) {
        clean += (c == '/' || c == '\\' || c == '\r' || c == '\t') ? ' ' : c;
    }
    clean.erase(0, clean.find_first_not_of(' '));
    if (clean.size() > 48) {
        clean.resize(48);
    }
    while (!clean.empty() && (clean.back() == ' ' || (static_cast<unsigned char>(clean.back()) & 0xC0) == 0x80)) {
        clean.pop_back();
    }
    if (!clean.empty() && (static_cast<unsigned char>(clean.back()) & 0x80)) {
        clean.pop_back();
    }
    return (clean.empty() ? "Text" : clean) + ".txt";
}

}  // namespace

std::optional<HttpResponse> handle_file_routes(ApiContext &context, const HttpRequest &request,
                                               const std::vector<std::string> &parts,
                                               const std::string &base_url) {
    Store &store = context.store;

    if (parts.size() == 3 && parts[1] == "files" && request.method == "GET") {
        std::optional<Attachment> known = context.file(parts[2], false);
        if (!known) {
            return error_response(404, "not_found", "No such file.");
        }
        std::ifstream in(store.files_directory() + "/" + known->id, std::ios::binary);
        std::ostringstream bytes;
        bytes << in.rdbuf();
        HttpResponse response;
        response.content_type = known->mime.empty() ? "application/octet-stream" : known->mime;
        response.body = bytes.str();
        return response;
    }

    if (parts.size() == 6 && parts[1] == "workspaces" && parts[3] == "conversations" &&
        parts[5] == "attachments" && request.method == "POST") {
        std::optional<Conversation> conversation = store.conversation(parts[4]);
        if (!conversation) {
            return error_response(404, "not_found", "No such conversation.");
        }
        std::vector<Part> form = multipart_parts(request);
        const Part *file = find_part(form, "file");
        if (!file || file->body.empty()) {
            return error_response(400, "invalid_request", "Expected a file.");
        }
        if (file->body.size() > upload_limit) {
            return error_response(413, "too_large", "Files are limited to 32 MB.");
        }
        if (std::string refusal = storage_refusal(context, file->body.size()); !refusal.empty()) {
            return error_response(403, "storage_full", refusal);
        }
        std::optional<Attachment> attachment =
            save_file(store, file->filename.empty() ? "file" : file->filename,
                      file->mime.empty() ? "application/octet-stream" : file->mime, file->body,
                      conversation->id, conversation->project);
        if (!attachment) {
            return error_response(500, "storage_failed", "Cannot save the file.");
        }
        return ok_response(attachment_json(*attachment, conversation->id, "", base_url));
    }

    if (parts.size() == 3 && parts[1] == "library" && parts[2] == "texts" && request.method == "POST") {
        json body = body_json(request);
        std::string content = json_text(body, "content");
        if (content.empty()) {
            return error_response(400, "invalid_request", "Expected some text.");
        }
        if (content.size() > upload_limit) {
            return error_response(413, "too_large", "Texts are limited to 32 MB.");
        }
        if (std::string refusal = storage_refusal(context, content.size()); !refusal.empty()) {
            return error_response(403, "storage_full", refusal);
        }
        std::optional<Attachment> attachment =
            save_file(store, text_filename(json_text(body, "title"), content), "text/plain", content, "", "");
        if (!attachment) {
            return error_response(500, "storage_failed", "Cannot save the text.");
        }
        return ok_response(attachment_json(*attachment, "", "", base_url));
    }

    if (parts.size() == 3 && parts[1] == "voice" && parts[2] == "transcriptions" &&
        request.method == "POST") {
        if (context.keys.openai.empty()) {
            return error_response(503, "unavailable",
                                  "Voice needs an OpenAI key in the [openai] section of auth.toml.");
        }
        std::vector<Part> form = multipart_parts(request);
        const Part *audio = find_part(form, "file");
        if (!audio || audio->body.empty()) {
            return error_response(400, "invalid_request", "Expected an audio file.");
        }
        const std::string model = "gpt-4o-mini-transcribe";
        std::string error;
        auto configured = context.keys.base_urls.find("openai");
        std::string openai_base_url = configured == context.keys.base_urls.end() ? "https://api.openai.com/v1"
                                                                                  : configured->second;
        std::string text = transcribe(openai_base_url, context.keys.openai, *audio, model, error);
        if (!error.empty()) {
            return error_response(502, "transcription_failed", error);
        }
        return ok_response({{"text", text}, {"model", model}});
    }
    return std::nullopt;
}

std::int64_t stored_bytes(const Store &store) {
    std::int64_t total = 0;
    for (const auto &[key, file] : store.settings_with_prefix("file.")) {
        total += file.int_or("size");
    }
    return total;
}

}  // namespace harmony
