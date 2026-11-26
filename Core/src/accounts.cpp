#include "accounts.h"

#include <algorithm>
#include <cmath>
#include <ctime>

#include "harmony/api.h"

namespace harmony {

using nlohmann::json;

namespace {

constexpr std::int64_t five_hours_ms = 5LL * 60 * 60 * 1000;
constexpr std::int64_t week_ms = 7LL * 24 * 60 * 60 * 1000;
constexpr const char *default_tier = "free";

// A plan's monthly price, in micro-dollars, after the App Store's 15%, keeps
// 20% as margin, so a person using every week in full costs 80% of what is
// left. A five-hour window is a quarter of a week, so the week cannot go in
// one sitting.
constexpr std::int64_t weekly_of(std::int64_t monthly_dollars) {
    return monthly_dollars * 1'000'000 * 85 / 100 * 80 / 100 * 12 / 52;
}

constexpr std::int64_t five_hour_of(std::int64_t monthly_dollars) {
    return weekly_of(monthly_dollars) / 4;
}

constexpr std::int64_t gigabytes(std::int64_t count) {
    return count * 1'000'000'000;
}

const std::vector<Tier> &built_in_tiers() {
    static const std::vector<Tier> tiers = {
        {"free", "Free", 250'000, 1'000'000,
         {entitlement::memory, entitlement::artifacts, entitlement::voice, entitlement::free_models},
         0},
        {"pro", "Pro", five_hour_of(19), weekly_of(19),
         {entitlement::memory, entitlement::web, entitlement::artifacts, entitlement::files, entitlement::voice, entitlement::vision,
          entitlement::images, entitlement::free_models, entitlement::cheap_models, entitlement::medium_models,
          entitlement::high_models},
         gigabytes(20)},
        {"max5x", "Max 5x", five_hour_of(99), weekly_of(99),
         {entitlement::memory, entitlement::web, entitlement::artifacts, entitlement::files, entitlement::voice, entitlement::vision,
          entitlement::work, entitlement::images, entitlement::free_models, entitlement::cheap_models,
          entitlement::medium_models, entitlement::high_models},
         gigabytes(100)},
        {"max10x", "Max 10x", five_hour_of(199), weekly_of(199),
         {entitlement::memory, entitlement::web, entitlement::artifacts, entitlement::files, entitlement::voice, entitlement::vision,
          entitlement::work, entitlement::tunnel, entitlement::vm, entitlement::images,
          entitlement::free_models, entitlement::cheap_models, entitlement::medium_models,
          entitlement::high_models, entitlement::premium_models},
         gigabytes(200)},
        // Not sold: the owner's own plan, to see real usage against a plan.
        {"max20x", "Max 20x", five_hour_of(398), weekly_of(398),
         {entitlement::memory, entitlement::web, entitlement::artifacts, entitlement::files, entitlement::voice, entitlement::vision,
          entitlement::work, entitlement::tunnel, entitlement::vm, entitlement::images,
          entitlement::free_models, entitlement::cheap_models, entitlement::medium_models,
          entitlement::high_models, entitlement::premium_models},
         gigabytes(400)},
    };
    return tiers;
}

Kten text_list(const std::vector<std::string> &values) {
    Kten list = Kten::list();
    for (const std::string &value : values) {
        list.push(Kten::text(value));
    }
    return list;
}

std::vector<std::string> texts(const Kten *list) {
    std::vector<std::string> out;
    if (list) {
        for (const Kten &item : list->items()) {
            out.push_back(entitlement_name(item.as_text()));
        }
    }
    return out;
}

std::vector<std::string> json_texts(const json &value) {
    std::vector<std::string> out;
    if (value.is_array()) {
        for (const json &item : value) {
            if (item.is_string()) {
                out.push_back(entitlement_name(item));
            }
        }
    }
    return out;
}

bool contains(const std::vector<std::string> &values, const std::string &value) {
    return std::find(values.begin(), values.end(), value) != values.end();
}

void add(std::vector<std::string> &values, const std::string &value) {
    if (!contains(values, value)) {
        values.push_back(value);
    }
}

void remove(std::vector<std::string> &values, const std::string &value) {
    values.erase(std::remove(values.begin(), values.end(), value), values.end());
}

// The window as it stands now: one that ended starts over empty.
void roll(std::int64_t &start, std::int64_t &used, std::int64_t length, std::int64_t now) {
    if (start != 0 && now >= start + length) {
        start = 0;
        used = 0;
    }
}

std::int64_t limit_of(std::int64_t tier_limit, std::int64_t boost) {
    return tier_limit < 0 ? -1 : tier_limit * boost / 100;
}

json window_json(std::int64_t start, std::int64_t used, std::int64_t limit, std::int64_t length, bool dollars) {
    json out = {{"resetsAt", start ? json(start + length) : json(nullptr)}};
    if (limit < 0) {
        out["percent"] = nullptr;
    } else {
        double share = limit == 0 ? (used > 0 ? 100.0 : 0.0) : 100.0 * static_cast<double>(used) / limit;
        out["percent"] = std::min(100.0, std::round(share * 10) / 10);
    }
    if (dollars) {
        out["usedDollars"] = used / 1e6;
        out["limitDollars"] = limit < 0 ? json(nullptr) : json(limit / 1e6);
    }
    return out;
}

// When the calendar month holding `now` began, in local time.
std::int64_t month_start(std::int64_t now) {
    std::time_t seconds = static_cast<std::time_t>(now / 1000);
    std::tm local{};
    localtime_r(&seconds, &local);
    local.tm_mday = 1;
    local.tm_hour = 0;
    local.tm_min = 0;
    local.tm_sec = 0;
    local.tm_isdst = -1;
    return static_cast<std::int64_t>(std::mktime(&local)) * 1000;
}

std::string wait_text(std::int64_t ms) {
    std::int64_t minutes = std::max<std::int64_t>(1, (ms + 59'999) / 60'000);
    if (minutes < 60) {
        return std::to_string(minutes) + " min";
    }
    std::int64_t hours = minutes / 60;
    if (hours < 48) {
        return std::to_string(hours) + " h " + std::to_string(minutes % 60) + " min";
    }
    return std::to_string(hours / 24) + " days";
}

}  // namespace

std::string entitlement_name(const std::string &name) {
    static const std::string prefix = "com.harmony.ai.";
    static const std::map<std::string, std::string> renamed = {
        {"attachments", "file_attachments"}, {"files", "file_attachments"}, {"web", "web_search"},
        {"voice", "voice_input"},           {"vision", "image_input"},    {"work", "work_mode"},
        {"tunnel", "machine_tunnel"},       {"vm", "cloud_vm"},           {"images", "image_generation"},
        {"accounts", "multi_accounts"},     {"model_settings", "background_models"},
        {"backfill", "memory_backfill"},    {"developer", "developer_tools"}, {"host", "host_machine"}};
    std::string shortened = name.starts_with(prefix) ? name.substr(prefix.size()) : name;
    auto found = renamed.find(shortened);
    return prefix + (found == renamed.end() ? shortened : found->second);
}

const std::vector<std::string> &all_entitlements() {
    static const std::vector<std::string> names = {
        entitlement::memory, entitlement::web,    entitlement::artifacts, entitlement::files, entitlement::voice, entitlement::vision,
        entitlement::work,   entitlement::tunnel, entitlement::vm,        entitlement::host, entitlement::images,
        entitlement::accounts, entitlement::model_settings, entitlement::backfill,
        entitlement::developer, entitlement::developer_ui,
        entitlement::free_models, entitlement::cheap_models, entitlement::medium_models,
        entitlement::high_models, entitlement::premium_models, entitlement::owner_models};
    return names;
}

std::optional<Accounts::State> Accounts::load(const std::string &user) const {
    std::optional<Kten> account = store_.setting("account." + user);
    if (!account) {
        return std::nullopt;
    }
    State state;
    state.tier = account->text_or("tier", default_tier);
    static const std::map<std::string, std::string> renamed = {
        {"tier1", "pro"}, {"tier2", "max5x"}, {"tier3", "max10x"}};
    if (auto found = renamed.find(state.tier); found != renamed.end()) {
        state.tier = found->second;
    }
    state.stored_tier = state.tier;
    if (state.tier == default_tier) {
        if (std::string paid = paid_tier(user); !paid.empty()) {
            state.tier = paid;
            state.paid = true;
        }
    }
    state.grants = texts(account->get("grants"));
    state.revokes = texts(account->get("revokes"));
    state.boost = account->int_or("boost", 100);
    state.created = account->int_or("created");
    state.blocked = account->int_or("blocked") != 0;
    state.enforce = account->int_or("enforce") != 0;
    if (std::optional<Kten> usage = store_.setting("usage." + user)) {
        state.five_hour = {usage->int_or("five_hour_start"), usage->int_or("five_hour_used")};
        state.weekly = {usage->int_or("weekly_start"), usage->int_or("weekly_used")};
    }
    if (std::optional<Kten> spend = store_.setting("spend." + user)) {
        state.month = {spend->int_or("month_start"), spend->int_or("month_used")};
        state.total = spend->int_or("total");
    } else {
        // Totals began after the limit windows; start them from this week.
        std::int64_t now = store_now();
        bool this_month = state.weekly.start >= month_start(now) && now - state.weekly.start < week_ms;
        state.month = {month_start(now), this_month ? state.weekly.used : 0};
        state.total = now - state.weekly.start < week_ms ? state.weekly.used : 0;
    }
    return state;
}

void Accounts::save(const std::string &user, const State &state) {
    store_.set_setting("account." + user, Kten::object("Account")
                                              .set("tier", state.paid ? state.stored_tier : state.tier)
                                              .set("grants", text_list(state.grants))
                                              .set("revokes", text_list(state.revokes))
                                              .set("boost", state.boost)
                                              .set("created", state.created)
                                              .set("blocked", std::int64_t{state.blocked ? 1 : 0})
                                              .set("enforce", std::int64_t{state.enforce ? 1 : 0}));
}

void Accounts::ensure(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (load(user)) {
        return;
    }
    State state;
    state.tier = user == owner_user() ? "owner" : default_tier;
    state.created = store_now();
    save(user, state);
}

Tier Accounts::tier(const std::string &id) {
    const Tier *known = nullptr;
    for (const Tier &candidate : built_in_tiers()) {
        if (candidate.id == id) {
            known = &candidate;
        }
    }
    if (std::optional<Kten> saved = store_.setting("tier." + id); saved && saved->get("name")) {
        return {id, saved->text_or("name", id), saved->int_or("five_hour"), saved->int_or("weekly"),
                texts(saved->get("entitlements")), saved->int_or("storage", known ? known->storage : -1)};
    }
    if (known) {
        return *known;
    }
    if (id == "owner") {
        return {"owner", "Owner", -1, -1, all_entitlements()};
    }
    return {id, id, 0, 0, {}, 0};
}

std::vector<std::string> Accounts::granted(const State &state, bool owner) {
    std::vector<std::string> names = owner ? all_entitlements() : tier(state.tier).entitlements;
    for (const std::string &name : state.grants) {
        add(names, name);
    }
    for (const std::string &name : state.revokes) {
        remove(names, name);
    }
    return names;
}

std::vector<std::string> Accounts::entitlements(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (!state) {
        return user == owner_user() ? all_entitlements() : std::vector<std::string>{};
    }
    return granted(*state, user == owner_user());
}

bool Accounts::entitled(const std::string &user, const std::string &name) {
    return contains(entitlements(user), name);
}

std::string Accounts::blocked(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (user == owner_user() && (!state || !state->enforce)) {
        return "";
    }
    if (!state) {
        return "Your account is not set up yet.";
    }
    Tier plan = tier(state->tier);
    std::int64_t now = store_now();
    roll(state->five_hour.start, state->five_hour.used, five_hours_ms, now);
    roll(state->weekly.start, state->weekly.used, week_ms, now);
    std::int64_t weekly = limit_of(plan.weekly, state->boost);
    if (weekly >= 0 && state->weekly.used >= weekly) {
        return "Weekly usage limit reached. Resets in " +
               wait_text(state->weekly.start + week_ms - now) + ".";
    }
    std::int64_t five_hour = limit_of(plan.five_hour, state->boost);
    if (five_hour >= 0 && state->five_hour.used >= five_hour) {
        return "Session usage limit reached. Resets in " +
               wait_text(state->five_hour.start + five_hours_ms - now) + ".";
    }
    return "";
}

void Accounts::charge(const std::string &user, const std::string &provider, const std::string &model,
                      const Usage &usage) {
    if (usage.empty()) {
        return;
    }
    std::int64_t micros = cost(provider, model, usage);
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (!state) {
        return;
    }
    std::int64_t now = store_now();
    for (auto [window, length] : {std::pair<Window *, std::int64_t>{&state->five_hour, five_hours_ms},
                                  std::pair<Window *, std::int64_t>{&state->weekly, week_ms}}) {
        roll(window->start, window->used, length, now);
        if (window->start == 0) {
            window->start = now;
        }
        window->used += micros;
    }
    store_.set_setting("usage." + user, Kten::object("Usage")
                                            .set("five_hour_start", state->five_hour.start)
                                            .set("five_hour_used", state->five_hour.used)
                                            .set("weekly_start", state->weekly.start)
                                            .set("weekly_used", state->weekly.used));
    if (state->month.start != month_start(now)) {
        state->month = {month_start(now), 0};
    }
    state->month.used += micros;
    state->total += micros;
    store_.set_setting("spend." + user, Kten::object("Spend")
                                            .set("month_start", state->month.start)
                                            .set("month_used", state->month.used)
                                            .set("total", state->total));
}

json Accounts::describe(const std::string &user, const State &state, bool dollars) {
    Tier plan = tier(state.tier);
    std::int64_t now = store_now();
    Window five_hour = state.five_hour;
    Window weekly = state.weekly;
    roll(five_hour.start, five_hour.used, five_hours_ms, now);
    roll(weekly.start, weekly.used, week_ms, now);
    json out = {
        {"tier", {{"id", plan.id}, {"name", plan.name}}},
        {"entitlements", granted(state, user == owner_user())},
        {"owner", user == owner_user()},
        {"blocked", state.blocked},
        {"usage",
         {{"fiveHour", window_json(five_hour.start, five_hour.used, limit_of(plan.five_hour, state.boost),
                                   five_hours_ms, dollars)},
          {"weekly", window_json(weekly.start, weekly.used, limit_of(plan.weekly, state.boost), week_ms,
                                 dollars)}}},
    };
    if (user == owner_user() || dollars) {
        std::int64_t month = state.month.start == month_start(now) ? state.month.used : 0;
        out["apiCost"] = {{"fiveHour", five_hour.used / 1e6}, {"week", weekly.used / 1e6},
                          {"month", month / 1e6}, {"total", state.total / 1e6}};
    }
    if (dollars) {
        out["user"] = user;
        out["grants"] = state.grants;
        out["revokes"] = state.revokes;
        out["boost"] = state.boost;
        out["created"] = state.created;
    }
    return out;
}

json Accounts::summary(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    return state ? describe(user, *state, false) : json::object();
}

json Accounts::list() {
    std::lock_guard<std::mutex> lock(mutex_);
    json out = json::array();
    for (const auto &[key, value] : store_.settings_with_prefix("account.")) {
        std::string user = key.substr(8);
        if (std::optional<State> state = load(user)) {
            out.push_back(describe(user, *state, true));
        }
    }
    return out;
}

bool Accounts::update(const std::string &user, const json &patch) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (!state) {
        return false;
    }
    if (patch.contains("tier") && patch["tier"].is_string()) {
        std::string id = patch["tier"];
        if (tier(id).name == id && !store_.setting("tier." + id)) {
            return false;
        }
        state->tier = id;
        state->paid = false;
    }
    for (const std::string &name : json_texts(patch.value("grant", json()))) {
        add(state->grants, name);
        remove(state->revokes, name);
    }
    for (const std::string &name : json_texts(patch.value("revoke", json()))) {
        add(state->revokes, name);
        remove(state->grants, name);
    }
    for (const std::string &name : json_texts(patch.value("clear", json()))) {
        remove(state->grants, name);
        remove(state->revokes, name);
    }
    if (patch.contains("enforce") && patch["enforce"].is_boolean()) {
        state->enforce = patch["enforce"].get<bool>();
    }
    if (patch.contains("blocked") && patch["blocked"].is_boolean()) {
        state->blocked = patch["blocked"].get<bool>();
    }
    if (patch.contains("boost") && patch["boost"].is_number_integer()) {
        state->boost = std::max<std::int64_t>(0, patch["boost"].get<std::int64_t>());
    }
    save(user, *state);
    return true;
}

void Accounts::reset_usage(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    store_.set_setting("usage." + user, Kten::object("Usage"));
}

bool Accounts::simulate_usage(const std::string &user, const std::string &window, double percent) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (!state || (window != "fiveHour" && window != "weekly")) {
        return false;
    }
    Tier plan = tier(state->tier);
    bool five = window == "fiveHour";
    std::int64_t limit = limit_of(five ? plan.five_hour : plan.weekly, state->boost);
    if (limit < 0) {
        return false;
    }
    std::int64_t now = store_now();
    Window &target = five ? state->five_hour : state->weekly;
    roll(target.start, target.used, five ? five_hours_ms : week_ms, now);
    if (target.start == 0) {
        target.start = now;
    }
    target.used = std::llround(static_cast<double>(limit) * std::max(0.0, percent) / 100);
    store_.set_setting("usage." + user, Kten::object("Usage")
                                            .set("five_hour_start", state->five_hour.start)
                                            .set("five_hour_used", state->five_hour.used)
                                            .set("weekly_start", state->weekly.start)
                                            .set("weekly_used", state->weekly.used));
    return true;
}

json Accounts::overrides(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    if (!state) {
        return {{"grants", json::array()}, {"revokes", json::array()}, {"enforce", false}};
    }
    return {{"grants", state->grants}, {"revokes", state->revokes}, {"enforce", state->enforce}};
}

std::vector<Tier> Accounts::tiers() {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<Tier> out;
    for (const Tier &known : built_in_tiers()) {
        out.push_back(tier(known.id));
    }
    for (const auto &[key, value] : store_.settings_with_prefix("tier.")) {
        std::string id = key.substr(5);
        if (value.get("name") && std::none_of(out.begin(), out.end(), [&](const Tier &have) { return have.id == id; })) {
            out.push_back(tier(id));
        }
    }
    return out;
}

bool Accounts::save_tier(const json &value) {
    std::string id = value.value("id", "");
    if (id.empty() || id == "owner" || !value.is_object()) {
        return false;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    if (value.value("reset", false)) {
        store_.set_setting("tier." + id, Kten::object("Tier"));
        return true;
    }
    Tier current = tier(id);
    if (value.contains("monthlyDollars") && value["monthlyDollars"].is_number()) {
        std::int64_t monthly = std::llround(value["monthlyDollars"].get<double>() * 100);
        current.five_hour = five_hour_of(monthly) / 100;
        current.weekly = weekly_of(monthly) / 100;
    }
    auto micros = [&](const char *name, std::int64_t fallback) -> std::int64_t {
        return value.contains(name) && value[name].is_number() ? std::llround(value[name].get<double>() * 1e6)
                                                               : fallback;
    };
    std::vector<std::string> names =
        value.contains("entitlements") ? json_texts(value["entitlements"]) : current.entitlements;
    store_.set_setting("tier." + id, Kten::object("Tier")
                                         .set("name", value.value("name", current.name))
                                         .set("five_hour", micros("fiveHourDollars", current.five_hour))
                                         .set("weekly", micros("weeklyDollars", current.weekly))
                                         .set("entitlements", text_list(names))
                                         .set("storage", value.contains("storageGB") && value["storageGB"].is_number()
                                                             ? static_cast<std::int64_t>(std::llround(value["storageGB"].get<double>() * 1e9))
                                                             : current.storage));
    return true;
}

std::int64_t Accounts::storage_limit(const std::string &user) {
    if (user == owner_user()) {
        return -1;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    return tier(state ? state->tier : default_tier).storage;
}

std::pair<std::string, std::string> Accounts::default_model(const std::string &tier) {
    std::optional<Kten> saved = store_.setting(tier.empty() ? "default_model" : "default_model." + tier);
    return saved ? std::pair{saved->text_or("provider"), saved->text_or("model")} : std::pair<std::string, std::string>{};
}

std::string Accounts::tier_of(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    return state ? state->tier : user == owner_user() ? "owner" : default_tier;
}

std::pair<std::string, std::string> Accounts::background_model_for(const std::string &user) {
    // The owner may sit on a sold tier to see usage against it, but its
    // background work still runs on the owner's own models when set.
    std::pair<std::string, std::string> route =
        user == owner_user() ? default_model("background.owner") : std::pair<std::string, std::string>{};
    if (route.second.empty()) {
        route = default_model("background." + tier_of(user));
    }
    if (route.second.empty()) {
        route = default_model("background");
    }
    return route.second.empty() ? default_model_for(user) : route;
}

std::pair<std::string, std::string> Accounts::default_model_for(const std::string &user) {
    std::pair<std::string, std::string> route =
        user == owner_user() ? default_model("owner") : std::pair<std::string, std::string>{};
    if (route.second.empty()) {
        route = default_model(tier_of(user));
    }
    return route.second.empty() ? default_model() : route;
}

void Accounts::set_default_model(const std::string &tier, const std::string &provider, const std::string &model) {
    store_.set_setting(tier.empty() ? "default_model" : "default_model." + tier,
                       Kten::object("Route").set("provider", provider).set("model", model));
}

}  // namespace harmony
