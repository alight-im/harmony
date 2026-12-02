# Harmony data

Everything Harmony shows lives in one KwiftDB database on the server (the
database of record). Each app holds a replica of the parts its queries read and
syncs it over QUIC (KiraDB spec section 8, KwiftDB `KwiftDBQUIC`). The app's replica keeps rows its queries stop holding
(`ReplicaRetention.keepReleased`, `Replica.harmony(in:)`), so what it showed
before stays readable offline until the server sends the current rows. There is no
REST or WebSocket API: apps read through queries and write through mutations,
and the server's AI worker writes through server-only mutations the leader runs (see Worker).

The tables, queries and mutations below are defined once in `HarmonyCore` and
given to both the server and the apps.

## Rules

- **Owner.** Every row belongs to one account. `owner` is the text identity the
  server's `authenticate` answers for the session's credentials. Every query
  and mutation reads and writes only rows whose `owner` is the caller's
  identity, and every table's primary key starts with `owner`, so a
  subscription holds exactly one account's rows. The exceptions are the
  tables the server publishes for everyone, `providers`, `plans` and
  `default_models`, and the server-only `account_identities`, whose keys
  have no `owner`; no query exposes `plans` or
  `default_models` to an app, except that `harmony-account` answers the
  caller's own plan (and, for the owner, every plan's id and name). Some owned tables hold secrets
  (`model_logins`, `model_login_requests`): their queries answer only the
  fields an app may see.
- **Sign-in.** `hello` credentials are a token as text. The app sends the
  device's Alight access token (`alt1.…`,
  infrastructure/alight-cloud-services/docs/ALIGHT_TOKENS.md; Alight Account
  issues it, never Cognito). The server verifies it offline with
  `AlightTokens`: the Ed25519 signature against Alight Account's keys
  (`ALIGHT_ACCOUNT_URL` `/v1/keys`), `issuer`, `expires` with 10 s leeway, and
  `client` = `harmony`. The identity is the Harmony account the token's
  active `account` (the person, or a linked work account, each its own
  Harmony account) is linked to in the server-only
  `account_identities` table. The owner is Harmony's own stable account id,
  never the token's subject:
  - An identity's account is linked once and never changes
    (`harmony-account-identity-link`, first write wins). The operator links
    an Alight Account to an existing account — such as one made while apps
    signed in with Clerk, whose id stays that Clerk user id, so nothing it
    owns moves — with `HARMONY_ACCOUNT_LINKS` (`subject=owner` pairs), which
    the server writes at start before it lets any Alight Account sign in; a
    subject already linked to another account is refused and logged, never
    overwritten. A person with no link gets a new account
    `account_<32 hex>` at their first sign-in; with
    `HARMONY_ALIGHT_NEW_ACCOUNTS=off` their sign-in is refused instead and
    their subject logged, so the operator can link them first.
  - `GET /account` with `Authorization: Bearer <token>` answers that owner
    as plain text; the app asks it before opening the account's replica.
  - Until Clerk sign-in ends, older apps still send a Clerk session token;
    the server verifies it (RS256 against the instance's JWKS, `exp`/`nbf`
    with 10 s leeway, `iss` = the Frontend API named by
    `CLERK_PUBLISHABLE_KEY`, session not pending) and the identity is the
    Clerk user id (`sub`). It ends at `HARMONY_CLERK_SIGN_IN_ENDS` (a UTC
    date) or when `CLERK_PUBLISHABLE_KEY` is removed. A token's unverified
    `iss` only picks the verifier.
  - A token starting `adt1.` is an Alight delegation token: another
    Alight service calling a hook for the person (HOOKS.md). The identity
    is the account the token's subject is linked to, never a new one, and
    the session may call only the hook functions its scopes name.
  - The token's `programs` claim (`alight:programs`, the person's Alight
    program memberships, infrastructure/alight-cloud-services/docs/PROGRAMS.md)
    is read at every `hello` and kept server-only in `account_programs`
    (`owner`: `programs`, `verified`), so the worker can check a program
    without the token (Model logins, Devin).
  - Fixed `token=account` pairs in `HARMONY_ACCOUNT_TOKENS` serve
    development and service clients. At least one way to sign in is set.
- **Ids.** Rows are named by ids the app makes (lowercase UUID text), so a
  conversation or message created offline already has its final id.
- **Time.** A mutation runs on the replica and again on the server, so it never
  reads the clock. Times are integer milliseconds since 1970, passed in the
  mutation's arguments (`at`). Server changes use the server's clock.
- **Typed.** Rows and arguments are Swift `Codable` structs stored as KwiftDB
  values (`ValueEncoder`/`ValueDecoder`). No JSON.
- **Model calls never run inside a mutation.** A mutation records a command;
  the worker sees the commit, runs the model and writes the reply.

## Tables

| Table | Primary key | Holds |
| --- | --- | --- |
| `projects` | `owner, project` | A project: title, description, archive and pin times, times. A project only groups: conversations, artifacts and pages name it (Projects) |
| `conversations` | `owner, conversation` | One conversation: project, title, kind, pin/archive times, run state, unread, model route and thinking level, active leaf, `folder` and `device`: where it works (Where a conversation works), `bashMode` (BASH_MODE.md), times, `failure`: why the last reply failed, nil otherwise, and `unsent`: the message that reply answered (text, attachments), taken out of the conversation (Streaming replies), `temporary`: `personalized` or `unpersonalized` while the conversation is temporary, nil otherwise (Temporary chats), `generatedTitle`: the title the worker last wrote, nil before one (Titles), `loadedTools`: the HSR tools a Work script loaded with `HSR.loadTools`, as called (`HSR.files.read`), nil before any (PLUGIN_ARCHITECTURE.md, Tool discovery), `openedApps`: the ids of the Apps whose UI was opened from the conversation, in the order first opened, nil before any (PLUGINS.md, App UIs in chats), `contextTokens`, `contextLimit` (model capacity) and `compactionTarget` (history compaction threshold): how full its context is, nil before the first reply (Context), `parent`: the conversation whose sub-agent it is, nil for every other, `steering`: messages waiting for a working reply's next step, nil when none (Sub-agents), `upgrade`: how a chat became Work (`after`, `reason`, `at`), nil for every conversation that did not (Where a conversation works), `review`: the code review this conversation is a session of, nil for every other (REVIEW.md, Review sessions) |
| `conversation_index` | `owner, position` | Ordered title/navigation index; position is a fixed-width reverse updated timestamp followed by conversation id. Created by schema backfill and maintained with conversation writes. |
| `project_conversation_index` | `owner, project, position` | Per-project ordered navigation entries, with bounded first-page subscription. |
| `messages` | `owner, conversation, message` | One message: parent (branching), role, text, thinking, parts (tool calls and results), blocks (the assistant's output blocks in order), attachments, delivery state, actual model, usage, times; while an assistant reply streams, its text and thinking are durable streams |
| `commands` | `owner, command` | One request for the worker: kind, conversation, target message, model route, state, failure; index `state, created` is the worker's queue |
| `preferences` | `owner` | Home model and thinking level, favorites and presets, title/memory/fallback model routes, profile text, the account's picture |
| `providers` | `provider` | The model catalog the server publishes: provider name, availability, models with display name, icon and reasoning efforts, `harmonyServes` (true on `openRouter` when the server has Harmony's key; nil otherwise) |
| `files` | `owner, file` | One stored file (attachment or Library text): name, type, size, file store key, where it came from; index `by-created` is `owner, created` |
| `artifacts` | `owner, artifact` | One artifact: type, title, language, content, the conversation and message that made it, project, times |
| `app_data` | `owner, app, key` | One app-owned opaque durable value: Kten bytes and update time (Apps and plugins) |
| `pages` | `owner, page` | One page, as Paper shows it (PAGES.md): parent, title, icon, section, typed blocks, order, project, version, changedBy, legacyBlocks, times. A save names the `version` it was made on and is refused when the page moved on; Paper then merges that version into its edits by block id, the later write winning, and saves again (PAPER.md, Saving and changes from elsewhere) |
| `work_folders` | `owner, folder` | The folders Work conversations can act in |
| `conversation_contexts` | `owner, conversation` | The token use of the conversation's last model call |
| `memories` | `owner, memory` | A fact kept about the person; index `by-created` is `owner, created` |
| `memory_pages` | `owner, page` | Detailed memory notes grouped by topic |
| `memory_documents` | `owner` | The profile document built from the memories, the work profile, and the backfill state |
| `memory_history` | `owner, entry` | The trail of edits to the profile and the pages |
| `accounts` | `owner` | The account's plan, entitlement overrides, limit boost, blocked and enforce flags, usage windows and spend |
| `plans` | `plan` | Plans the operator defined or changed (server-wide) |
| `apps` | `owner, app` | An App the account has: `name`, `enabled`, `current` (the version every device installs while enabled), `builtIn`, `updated` (PLUGIN_ARCHITECTURE.md, Every device holds only its installed Apps) |
| `app_versions` | `owner, app, version` | One uploaded `.hsr` of an App, the five newest kept: `file` (in the file store), `size`, `sha256`, `uploaded`, and `details` (what the Apps pages show and the Work prompt reads: its functions, each with `header`, `description`, `access` and its `group`; its `groups`, each `name`, `module`, `summary`; its `skill`; its `build`; PLUGIN_ARCHITECTURE.md, Script interfaces). `groups`, `skill` and `build` are optional: rows of Apps published before them have none |
| `subscriptions` | `owner` | The account's App Store subscription (Accounts) |
| `default_models` | `scope` | The server's default model per scope (server-wide) |
| `model_logins` | `owner, login` | One model login the account linked (Model logins): `provider`, `email`, `order`, credentials, usage windows |
| `model_login_requests` | `owner, request` | A sign-in in progress (Model logins) |
| `librarian_asks` | `owner, ask` | Requests Work scripts made of the librarian, and their answers (Asking the librarian) |
| `prompt_caches` | `owner, model` | The prefix one model was last sent: the shared instructions (`instructions`), the memory they hold (`profile`, `pages`) and how many `memory_history` entries it includes (`memoryEntries`), the tool names (`tools`), when that prefix leaves the provider's cache (`expires`), `updated` (Memory in prompts). Server-only; no query reads it |
| `tunnel_devices` | `owner, device` | A computer the account set up to run Work's tools (Tunnel): `name`, `platform`, `keyHash`, `seen`, `created`, `hostTools`, `missingTools` |
| `tunnel_calls` | `owner, call` | One tool call sent to a computer (Tunnel): `device`, `conversation`, `input`, `state`, `output`, times |
| `device_logs` | `owner, device, entry` | A debug build's log line until the server has written it to its own log: `level`, `label`, `message`, `metadata` (`key=value` pairs), `at` (Device logs). No query reads it, so it never syncs to a device |
| `model_usage` | `owner, call` | One model request the server made: purpose, conversation, reply, round, provider, model, login, status, fresh, cache-read, cache-write, output and reasoning tokens, API-price cost, the login's usage windows, and the cache diagnosis (outcome, cause, detail, missed tokens). Kept ninety days; read by `harmony-model-usage` (docs/USAGE.md) |
| `recordings` | `owner` | A context export session's state: `started` (when it began; 0 when not recording), `session`, `updated` (Context export) |
| `review_settings` | `owner` | The account's code review settings: `reviewers` (one to five `model`/`thinking` choices), `judge`, `folder` (the Work folder reviews run in), `updated` (REVIEW.md, Settings) |
| `code_reviews` | `owner, review` | One code review of one change: the change (`system`, `repository`, `change`, `revision`, `title`, `url`, `snapshot`), the settings it started with (`folder`, `reviewers`, `judge`), `state`, `sessions`, `reports`, `decision`, `publication`, the adapter call out (`call`, `attempts`, `due`), `waiting`, `failure`, times (REVIEW.md, Data) |
| `account_identities` | `issuer, subject` | Server-only: an outside sign-in identity (the Alight Account pool and the person's Cognito `sub`) and the Harmony account it signs in as: `owner`, `linked` (`operator` or `new`), `created` (Rules, Sign-in). No query reads it |
| `account_programs` | `owner` | Server-only: the Alight programs the account's last verified token carried, `programs` and `verified` (Rules, Sign-in). No query reads it |
| `hook_requests` | `owner, hook` | One hook another service called for the account (HOOKS.md): `actor`, `kind`, `review`, `organization`, `seat`, `subject`, `at`; index `hook_requests_by_time` is `owner, at` |

### App data

`app_data` stores durable plugin state in KwiftDB. Each row is private to the
signed-in owner and stable app id, then keyed by the app. The `harmony-app-data`
query accepts an app id and returns only that app's values; the save and delete
mutations also require the app id. A value is opaque Kten-encoded bytes to the
host and is limited to 16 MiB. Apps can use `HarmonyAppData` in their HSR plugin
to watch, save, decode and delete `Codable` values. Closing an app, helper or
script does not discard these rows.

### Message blocks

`messages.parts` holds the tool calls of an assistant message with their
results (`call`, `tool`, `input` as text, `output`, `error`, `state`).
`messages.text` and `messages.thinking` are the display copies: the text
blocks, and the reasoning blocks, each joined with a blank line.
`messages.blocks` keeps what a provider needs when the history is sent back:
the blocks of the assistant message in the order the model produced them,
each with a `kind`:

| `kind` | Fields |
| --- | --- |
| `text` | `text`; `phase` (the Responses API's `commentary` or `final_answer`) when there is one |
| `reasoning` | `text`; `signature` (the provider's proof, handed back with the block); `origin` (`responses` when the block came through the Responses API, whose signature only that API takes back); `fullReasoning` (true when the text is full reasoning, not a summary that cannot stand in for a signed provider item when another model receives the history) |
| `call` | `call`: the `parts` entry's `call` id; the call's name, input and result are in that part |

A user or system message has no blocks. Empty `signature`, `origin` and
`phase` are left out.

The worker writes the blocks as the reply streams, in the order the model
produces them: each text or reasoning delta extends the last block when it is
of the same kind and opens a new block otherwise, and each tool call adds a
`call` block when it starts. A block's text is made of the same deltas as the
text or thinking stream, so the texts of one kind's blocks, joined without a
separator, are where that stream starts. `harmony-reply-parts` writes the
blocks with the parts: when a tool call starts or settles, while its live
output is written, and at the first flush after a block opens, after that
flush's stream appends. Between those writes the newest text and thinking are
only in the streams; what a stream holds beyond its kind's blocks (counted in
UTF-8) belongs at the end of the blocks: the kind the last block is extends
that block, and the other kind follows as a new block
(`MessageRecord.streamedBlocks`). `harmony-reply-finish` applies the same rule
to the final text and thinking, so a settled reply's blocks are complete and
in the order they streamed.

The app shows an assistant reply in its block order. Consecutive reasoning and
`call` blocks form one activity group, a collapsed row ("Thought, used 2
tools") whose details list them; a text block, or an artifact card, closes the
group and shows in place, and the activity after it starts a new group. A
reply with no blocks (written before replies kept them) shows its thinking and
calls as one group, then its text.

### Files

The database keeps a file's metadata (`files`) and the key of its bytes; the
bytes live in a **file store**, an object store addressed by `FileKey`. The
`FileStore` protocol (`HarmonyCore`) has `put` (the bytes as an asynchronous
sequence of chunks, stored all at once or not at all, replacing what is
there), `get` (the bytes as chunks; throws `notFound`), `metadata` (size, or
nil: `exists` is built on it) and `delete` (a missing key is not an error). A
backend such as S3 implements the protocol; nothing else changes.

A key is segments joined by `/`, each 1 to 200 characters of `A-Z a-z 0-9 . _ - =`
that does not start with `.`, at most 512 characters in all. The key of a
file an account stored is `files/<owner>/<file>`; characters of `owner`
outside `A-Z a-z 0-9 _ -` are written as `=` and the two hex digits of each
UTF-8 byte.

`LocalFileStore` is the one backend now: key `files/u/f` is the file
`<root>/files/u/f`, written through a temporary file under `<root>/.incoming`
and moved into place, using only Foundation. The server's root is
`HARMONY_FILES_DIRECTORY` (default `files` inside `HARMONY_DATA_DIRECTORY`);
it creates the directory at start. The protocol and the local backend are in
`HarmonyCore` because the server and the migration tool both use them and an
app may too.

`files.location` and `attachments[].location` hold the store key, never a
URL; they are nil when the bytes are not stored. `files` has one row for every
stored file, including Library texts that belong to no conversation
(`conversation` nil): `file` (its id), `filename`, `mimeType`, `size`,
`location`, `created`, `conversation`, `message` (the message that
carried it) and `source` (such as `chatgpt`) when not a plain upload.

#### Moving bytes

Apps move a file's bytes over HTTP on the server's HTTP port
(`HARMONY_HTTP_HOST`, `HARMONY_HTTP_PORT`); the box serves it as
`https://harmony.sunday-cloud.com` through its Cloudflare tunnel. Every
request carries `Authorization: Bearer <token>`, the token a sync `hello`
sends; the account it signs in as is the owner, so a request only reaches
keys under `files/<owner>/`. A missing or refused token answers 401, a file
id a key cannot hold 400.

- `PUT /files/<file>` stores the body as `files/<owner>/<file>`, replacing
  what is there, and answers 201 with the key as text. `<file>` is an id the
  app mints for the attachment (a lowercase UUID). A body over 50 MB (V1's
  limit) answers 413 and stores nothing. Only the bytes: the metadata reaches
  `files` with the message that carries the attachment.
- `GET /files/<file>` answers the bytes as `application/octet-stream` with
  their length, cacheable as immutable (an id never names other bytes), or
  404 when none are stored. The app knows the type from the attachment or
  `files` row.

- `GET /apps/<app>/<file>` answers a published App's `.hsr` or icon
  (`apps/<app>/<version>.hsr`, `.png`) to any signed-in account, the same
  way; these keys are shared, not under an owner.

### Model endpoints

The same HTTP port serves the providers the account's model logins reach,
as the providers' own APIs, so an ordinary tool (Claude Code with
`ANTHROPIC_BASE_URL` and `ANTHROPIC_AUTH_TOKEN`, the Codex CLI, a script)
uses the account's logins without speaking sync. The token signs in the
same way as everywhere else — `Authorization: Bearer` or `x-api-key` — and
the request runs as that account: the same login choice, token refresh and
usage accounting as a reply, because the request goes through the same
transport (`ModelLoginScope` set to the caller's account, `conversation`
nil).

- `POST /v1/messages` and `POST /v1/messages/count_tokens` forward to
  Anthropic's Messages API. The client's headers pass through except its
  credentials and hop-by-hop fields; the OAuth beta is added to
  `anthropic-beta` when missing, `anthropic-version` defaults to
  `2023-06-01`, and the body's `system` is made to open with Claude Code's
  identity block, which Anthropic requires of OAuth tokens (a system that
  already opens with it is left alone). The login's token signs the
  request.
- `POST /v1/responses` forwards to OpenAI's Responses API at
  `https://api.openai.com/v1/responses` the same way, with `store` always
  rewritten to `false`: subscription logins cannot store.
- `GET /v1/models` answers the model ids the caller's logins serve (their
  `served` lists), each entry carrying both APIs' fields (`id`, `object`,
  `created`, `owned_by`, `type`, `display_name`).
- The provider's raw response is streamed back: its status, its headers
  (minus hop-by-hop fields and `content-length`) and its body bytes as they
  arrive, SSE included. A failure before the request leaves — no login, no
  login that serves the model, every login out of usage — answers the
  status the failure carries (401, 404, 429) with `{"error":{"message":…}}`.
- A body over 64 MB answers 413.

An app uploads an attachment first, then sends the message with the
attachment's `location` set to the key the upload answered. The apps upload
each file as soon as it is added to the composer (a photo converted to JPEG
first when its type or size needs it), show its progress on its thumbnail,
and keep the message from being sent until every file is stored; a failed
upload offers a retry and removing the file cancels its upload. `harmony-send`
refuses a `location` that is not the caller's key for that attachment id,
and adds a `files` row for each attachment with a location that has none
yet (`conversation` and `message` set, `created` the send's `at`); an edit
that carries the attachment again keeps the first row.

### Memory

The memory engine is V1's, run by the worker on every instance (prompts in
`MemoryPrompts.md` and `AgentPrompts.md`):

- **In replies.** The `agent.memory` section of the instructions holds V1's
  memory rules, the profile document and the index of memory pages (one
  `- [[page]] title: summary` line each). Replies get the tools
  `read_memory_page`, `search_memories` (facts and pages ranked by shared
  words, a page's title and summary counting twice), `remember`,
  `revise_memory` and `save_memory_page`.
- **The librarian** (`MemoryLibrarian`) works through one queue, a job at a
  time, on the person's `backgroundModel`, else GPT 6 Luna (`openAI/gpt-6-luna`);
  a job that fails there runs once more on `fallbackModel` (Background and
  fallback models). A rewrite that failed is tried again after an hour, or as
  soon as one of the account's logins changes (a new sign-in or refresh token).
  After every completed reply it asks the model, through a forced
  `file_memories` tool call, what the exchange adds: new facts become
  `memories` rows (`source` the conversation; a fact with the same text,
  ignoring case, is not added again) and page notes are folded into their
  page, or start one. Saved facts wait 20 seconds for others and are then
  folded into the profile in one pass. `revise_memory` accepts an ordered
  list of independent corrections or removals and queues one job for each;
  each job is applied separately and writes its own profile history entry.
  Rebuilding the profile, the model may read and rewrite the pages the change
  affects (`read_memory_page`, `update_memory_page`), creating a focused page
  when older or rarely useful detail should leave the day-to-day profile. It
  ends on the full new document. A secret-looking fact, page or note is never
  kept, and a page needs 20 characters.
- **Quiet.** Filing runs in the background and shows nothing in the
  conversation.
- **Writes** go through server-only mutations (Worker). A document is written
  only while the row is still at the version the librarian read, so a hand
  edit made meanwhile is never overwritten; the librarian redoes the edit
  once on the new document. Every write adds a `memory_history` entry: the
  details are V1's (`Folded N new facts into the profile.`, one `Applied a
  correction: …` per correction, `Created from a conversation.`, `Updated
  with detail from a conversation.`, `Updated to match a memory change.`,
  `Created while organizing memory.`, `Created the page during a conversation.`,
  `Rewrote the page during a conversation.`), plus `Edited by hand` and
  `Deleted by hand` for a person's edit of the profile or a page and a
  page's deletion.
- **Origins.** Every entry records the conversation that caused it
  (`conversation`): the one whose exchange was mined, or whose reply called
  `remember`, `revise_memory` or `save_memory_page`; the page edits the
  librarian makes while folding or correcting carry the origin of that fold
  or correction. A fold takes in facts from whichever conversations sent
  them in its 20 seconds, and writes one profile entry for each of those
  conversations (`Folded N new facts into the profile.` with that
  conversation's facts), all with the one document write, so each entry
  has a single origin. Hand edits, hand deletions and personality rewrites
  have none (nil), and so do the page edits of a fold whose facts came from
  more than one conversation. A hand edit of the profile records in
  `changes` the lines it removed and added (`Removed: …`, `Added: …`).
- Regenerating the profile from all memories and the backfill over old
  conversations are not ported yet.

#### Memory in prompts

The instructions are two parts: the shared `agent` section (the base text and
`agent.memory`), the same in every conversation, and `agent.conversation`
(the project and the conversation summary) after it. Providers cache a
prompt's prefix per model, and every request that uses it starts the cache's
lifetime over. `prompt_caches` keeps, per person and model (the catalog
identity, `provider/family/variant/version`; Work has a separate `#work`
scope), the whole prefix that model was
last sent: the shared instructions as rendered (`instructions`), the profile
and page index they hold (`profile`, `pages`) and the names of the tools
offered (`tools`), with `expires`: the last request's time plus the
provider's cache lifetime (one hour for Anthropic, whose cache markers the AI
SDK sets for an hour; five minutes for every other provider).

When a reply starts and that model-and-scope row has not expired, the reply
sends the row's instructions and offers only the row's tools, so the cached
prefix stays valid: nothing in it changes while it is warm. Ordinary
conversations share the ordinary scope. A Work conversation with a computer
folder has its own `#work` scope, so a warm ordinary prefix cannot hide its
tunnel tools, and one without a computer the `#work-memory` scope; both hold
Work memory instead of the main memory (Work memory). Bash mode adds
`#bash`. When the tools the reply would offer now differ from
the row's, Harmony's tools changed (a deploy added or removed one): the reply
offers its current tools and the row takes them, so a new tool is never
hidden by a pin that stays warm.

**Memory changes.** The row records how many `memory_history` entries its
memory includes (`memoryEntries`: every entry numbered below it), read in
the same transaction as the profile and pages it holds. While the row is
warm, the memory changes since are told with the user's turn, never in the
prefix, and only as changes, never the whole memory:

- The reply reads the entries from `memoryEntries` on, leaving out those
  whose `conversation` is the reply's own: its model saw them happen, so the
  conversation that caused a change never receives it.
- The transcript records which entries it has been told (`memorySeen`:
  `from` and `to`, every entry in between other than the conversation's
  own). It is kept with the transcript (`agent-transcripts`), so a branch
  made from an earlier message knows only what its own messages were told,
  and the transcript is never searched for an earlier copy.
- The turn starts with the `agent.memory-update` section holding the
  entries read that `memorySeen` does not cover: each profile entry's
  detail and `changes` in order (`agent.memory-update.profile`), then each
  page the entries touched, once, with its index line as it is now
  (`agent.memory-update.pages`), or as deleted
  (`agent.memory-update.deleted-pages`). Page text is never sent; the model
  reads a page when it needs it.
- Afterwards `memorySeen` covers the entries from `memoryEntries` to the
  newest, joined with what it covered when the two ranges meet. A range
  wholly below the row's `memoryEntries` is dropped: the instructions hold
  it. So each change reaches each conversation once, a conversation moving
  between models or scopes is told what the new prefix lacks and nothing it
  was already told, and once a row expires and is written with the current
  memory, no conversation is told changes the new prefix already holds.
- When the update would be longer than the whole current memory (a long
  warm row and a new conversation), the turn gets the whole memory instead,
  in the `agent.memory-replace` section, and `memorySeen` then covers every
  entry.
- A compaction clears `memorySeen`, since the summary may have dropped
  earlier updates; the next turn tells again what the instructions lack.
- A row written before `memoryEntries` existed cannot say what its prefix
  lacks and is used as if it had expired.

**Instructions.** If the prompts themselves changed (a deploy, or a new
personality), the user's turn starts with the `agent.instructions-update`
section holding the whole current instructions, written with the memory the
row holds so the update stays the same while the row is warm. A transcript
that already holds the same update does not get it again. A turn that gets
it is told the memory changes since the row's `memoryEntries` again, since
the update replaces the instructions earlier updates came after. Tools added
since stay hidden until the row expires.

Once the row has expired, the reply sends the current instructions and tools
and the row takes them, with the current `memoryEntries`. The row's
`expires` is set when the reply starts and again when it ends.

#### Work memory

Work conversations (`kind` `work`) have a memory of their own beside the main
one: the **work profile** (`memory_documents.work`) and the **work pages**
(`memory_pages` rows with `work` true). It is meant to stay small: where the
person's projects live, how they are built, tested and shipped, the rules they
set, and one-line mentions of what was finished.

- **What each conversation gets.** A Work conversation's instructions hold
  only the work profile and the index of work pages, in the
  `agent.work-memory` section in place of `agent.memory`; never the main
  profile. It reads the main profile on demand with `read_main_profile`, and
  any page, main or work, with `read_memory_page`; `search_memories` searches
  both. An ordinary conversation gets everything except Work memory: its
  instructions, index, `read_memory_page` and `search_memories` never show a
  work page or the work profile.
- **What a Work conversation saves.** `remember` and `revise_memory` there
  act on the work profile, and `save_memory_page` writes work pages. Each
  memory writes only its own pages: a page id the other memory holds is
  refused, so Work never rewrites a main page and an ordinary conversation
  never a work page.
- **Prefixes and changes.** A Work conversation's prompt-cache scope is its
  own (`#work` with a computer, `#work-memory` without one; Memory in
  prompts), so its prefix holds Work memory and its memory changes are Work
  memory's: `work-profile` and `work-page` entries of `memory_history`. An
  ordinary conversation is told only `profile` and `page` entries. Entries
  are numbered in one trail for both, so `memoryEntries` and `memorySeen`
  work the same way in either.
- **Kept in sync.** The librarian owns both memories and keeps them
  consistent (The librarian, below). Work memory is plain notes: it is not
  written in a personality's voice and a personality rewrite leaves it as it
  is.
- **The librarian's part.** After a Work reply, the librarian files the
  exchange with `memory.work-mine` through a forced `file_work_memories`
  call: `facts` for the work profile, `pages` (small notes for work pages)
  and `chat`, one-line mentions for the main memory, given only when the
  exchange matters outside Work (a project shipped, a big subsystem now
  exists). Most exchanges add nothing. A mention becomes a `memories` row
  (`source` the Work conversation) and is folded into the main profile like
  any fact. Work facts are folded into the work profile with
  `memory.work-librarian`, whose rules keep it small: short mentions over
  detail, a work page for lasting detail, nothing about one task, and the
  profile returned unchanged when nothing is worth keeping. A correction is
  applied to the profile it was made in (`memory.task.revise` or
  `memory.task.revise-work`) and then to the other one
  (`memory.task.revise-sync`), which is written only when it states the
  corrected claim and so changes; each write has its own history entry.

#### Asking the librarian

A Work script asks the librarian, Luna, in plain words with
`HSR.librarian.ask(_:)` (PLUGIN_ARCHITECTURE.md, Asking the librarian). It
answers a small `summary` and at most five `mentions`, each the exact `text`
from one page (or `profile`, `work-profile`) and that `page`, so the model
need not read the page again.

- The computer's connection calls `harmony-librarian-ask` with a new `ask`
  id, the script's conversation and the request (at most 4,000 characters),
  which adds a `queued` `librarian_asks` row, and follows the row with the
  `harmony-librarian-ask-state` query until it is `answered` or `failed`,
  for at most 120 seconds.
- Every instance's librarian looks for `queued` rows every second and takes
  one with `harmony-librarian-ask-claim`, which only one instance wins
  (`answering`, `instance` set). It answers beside its job queue, since a
  script is waiting, on the person's background model, then once on the
  fallback model if that fails.
- The model gets `memory.answer` and the request with the index of every
  page (work pages marked), and the tools `search_memories`,
  `read_memory_page`, `read_main_profile`, `read_work_profile`,
  `update_memory_page` (work pages only, the change's `conversation` the
  asker's, so the asking conversation is never told it back) and
  `answer_request`, which it calls once at the end. A mention whose text is
  not found verbatim in the page or profile it names is dropped, the summary
  is cut at 1,500 characters and the mentions at five; a model that never
  calls `answer_request` answers its final text as the summary.
- `harmony-librarian-ask-finish` writes the answer (`answered`) or the error
  (`failed`, `failure`). Rows last changed more than an hour ago are deleted
  hourly (`harmony-librarian-asks-prune`).

- `librarian_asks`: `ask` (id, made by the caller), `conversation` (the asking script's; nil when none), `request`, `state` (`queued`, `answering`, `answered` or `failed`), `answer` (`summary`, `mentions`: `page`, `text`), `failure`, `instance` (the instance answering it), `created`, `updated`.

- `memories`: `memory` (id), `text` (one self-contained fact), `reason`, `source` (`manual`, `tool`, or the id of the conversation it was mined from), `durability` (`long_term`, `short_term` or `temporary`; nil when not stated), `created`.
- `memory_pages`: `page` (a kebab-case slug the profile points at as `[[page]]`), `title`, `summary`, `content` (Markdown without the title), `created`, `updated`, `work` (true for a work page; nil for a page of the main memory, Work memory).
- `memory_documents`: `document` (the profile, Markdown), `version` (counts each change), `voice` (the personality the document and pages are written in; nil before voices, Personality), `manualEdited` (when a person last edited it by hand; nil when only the model has), `updated`, `work` (the work profile, Markdown; nil before there is one, Work memory), `workVersion` (counts each change to it), and `backfill`: `status` (`running`, `completed` or `stopped`), `processed` (conversations looked at), `added` (memories added), `error`, `updated`.
- `memory_history`: `entry` (position in the trail from 0, oldest first; the next edit takes the next number), `at`, `kind` (`profile` or `page`, or `work-profile` or `work-page` for Work memory), `title` (the page; nil for the profile), `page` (the page's id; nil for the profile and for entries written before migration 4), `detail`, `changes` (what the edit changed: the facts folded in, the correction applied, the lines a hand edit of the profile removed and added, or the page text written; nil when unknown, as for hand edits of a page and entries written before it existed), `reason` (why: the reasons given with the facts, or what prompted the edit; nil when unknown), `conversation` (the conversation that caused the edit; nil when none did alone, Origins). Every entry is kept: conversations are told changes by entry number.

### Personality

Harmony speaks in a personality the person chooses in settings:
`professional` (cold and concise), `friendly` (the default: warm, nice to
talk to) or `enthusiastic` (very excited, warm and fun). `preferences`
carries it as `personality` (nil means `friendly`), so it is one per account,
the same on every device. A personality is not a costume over one cold
prompt: it decides the voice of everything the model ever reads, because a
model answers in the register its context is written in.

- **The instructions** are written per personality: the reply's prompt
  section is `agent.professional`, `agent.friendly` or
  `agent.enthusiastic`, each a full voice charter that ends in the shared
  `{{memory}}` rules. Changing the personality changes the instructions, so
  a warm conversation moves to the new voice through the same
  `agent.instructions-update` mechanism as a deploy's prompt change (Memory
  in prompts); nothing is re-sent that a transcript already holds.
- **The memory** — the profile document and every memory page — is written
  in the personality's voice by the librarian, at the cost of the tokens the
  warmth takes: a model that reads warm, personal memory answers warmly and
  with depth, where the same facts as a cold datasheet read back as a
  datasheet. `memory_documents.voice` records which personality the document
  and the pages are written in (nil for memory written before voices). The
  facts are the personality's no matter the voice: rewriting changes how they
  are written, never what they say — nothing is invented, dropped or
  softened.
- **Rewriting.** The librarian keeps the voice current: when the
  personality and the memory's voice differ, it rewrites the document and
  every page in the personality's voice before any other job for that
  account, and stamps `voice`. So switching the personality in settings is
  all a person does; memory written before voices existed is rewritten the
  same way the first time the librarian looks. While a rewrite is queued or
  running, replies go on with the memory as it is: the voice of a fact never
  decides whether it is used.

### Where a conversation works

Every conversation, chat or Work, picks where it runs when it is made: a
computer and a folder on it. Chat and Work stay two kinds of conversation
(`kind` `chat` and `work`), listed in two tabs; a chat switches to Work, once
and one way, when the model decides the request needs real work.

- **Where.** `conversations.device` is the computer: a `tunnel_devices`
  id, or nil for Cloud (the server). `conversations.folder` is the folder:
  the `path` of one of the owner's `work_folders` on that computer, nil only
  when the computer has none. Both are set when the conversation is made,
  from `NewConversation.folder` and `device`; a sub-agent takes its parent's.
  An app that sends no `device` (older apps) gets the computer of the
  owner's first Work folder at that `path`, or Cloud when Cloud has a folder
  there.
- **Picking them.** Chat's home page shows Work's own controls, the same
  computer and folder controls, in the same place above the new-chat
  composer and only while the composer is up, as Work's new-chat page. Both pages share the pick, kept on
  each device: the computer last picked, and the folder last picked while it
  is on that computer, else that computer's first folder. A person who never
  touches them still gets both. An existing conversation shows no picker: its
  place is its own.
- **What the place gives.** Only `kind` `work` acts in it: Work's tunnel
  tools run on `device` in `folder` (Tunnel). A chat's place is where it
  works once it switches.
- **The model switches** with the chat tool `switch_to_work` (`reason`, one
  line the person sees), given only to replies in a `chat` that is not a
  sub-agent. The worker switches with `harmony-work-switch`, which sets
  `kind` `work` and `upgrade`: `after` (the reply that called the tool),
  `reason` and `at`; the conversation keeps its `folder` and `device`. It
  refuses a conversation that is not a chat or is a sub-agent, and answers a
  conversation the same reply already switched unchanged, so a retried call
  is harmless. The tool answers "Switched to Work in `<path>` on
  <computer>." (on Cloud, "with no computer tools") and the reply is handed
  over: after that round's tools have answered, the harness ends the chat run
  (`AgentRunResult.handedOff`) and the worker reads the conversation again,
  builds a Work reply's prompt, tools and memory, and continues the same
  transcript in the same assistant message with the
  `agent.work-switch-continue` note as the next user turn. The reply's text,
  tool calls and usage add up across both parts; titles and the librarian
  treat the reply as Work's.
- **What it gets.** From the switch on, replies are Work replies: Work
  memory (the work profile and work pages, never the main profile; Work
  memory) and the Work prompt-cache scope, no tool-round limit, and the
  tunnel tools when its computer is not Cloud (Tunnel). Memory filed from
  the chat before the switch stays in the main memory.
- **Where it is listed.** It is a Work conversation: the Work tab lists it,
  and the Chat tab's sidebar marks it Work as it marks every Work
  conversation. Opening it lights the Work tab.
- **In the transcript.** The apps show the switch under the `after` reply:
  "Switched to Work", the folder's name and computer, and the model's
  `reason`, beside the reply's own `switch_to_work` call.
- **Conversations made before places** get them from migration 6
  (Database migrations).

### The Work list

The apps' Work list, most recently active first (`updated`), narrows its
conversations with a filter
button at the top right of its navigation bar, in the manner of Photos,
from what the `conversations` rows already hold; the choices are kept on
each device. The button fills while anything is left out.

- **Filter:** All Conversations, Pinned (`pinned`), Running Now (`runState`
  not `idle`), Needs Attention (`failure`) or Unread (`unread`).
- **Machines:** Cloud and every computer (`device`), each on or off.
- **Folders:** every folder Work conversations use (`folder`), and No
  Folder, each on or off.
- **Types:** Work, Reviews (`review`; off by default, REVIEW.md) and
  Switched from Chat (`upgrade`).
- **View Options:** Show Archived (`archived`), Group By (pinned and
  recent, machine or folder) and Compact Rows.

Rows show the title with a pin, spinner, warning or unread dot, and below
it the machine, folder, type and when it last changed.

### Projects

A project holds no content of its own: it is a title, a description and the
things that name it. A conversation, an artifact and a page each belong to at
most one project, through their own `project` field (nil when in none), so
moving one into a project takes it out of the one it was in. Each of the three
tables has the index `by-project` (`owner, project`). There is no project
memory: the account's memory serves every conversation.

- `projects`: `project` (id), `title`, `description` (nil when empty), `archived` (when it was archived; nil when it is not), `pinned` (when it was pinned to the top of the Projects list; nil when it is not), `created`, `updated`. In `harmony-project-save`, `pinned` true pins (keeping the first pin time), false unpins and nil keeps it as it is. The worker gives the description to the model in the system prompt of the project's conversations.

#### Upgrading a database with workspaces

Databases made before projects had `workspaces`, `workspace_states` and
`workspace_routes`, and a `workspace` column on `conversations`, `pages` and
`files`. `HarmonySchema.install` upgrades such a database at server start,
before it checks the tables (`ProjectsUpgrade`); a database without a
`workspaces` table is left alone, so the step is safe on every start.

1. Each `workspaces` row of kind `project` becomes a `projects` row with the same id: `goal`, else `summary` (when not empty), is the `description`; status `archived` sets `archived` to the row's `updated`. Personal and Work workspaces are not projects.
2. `conversations`, `pages` and `files` are remade with their current schema: the `workspace` column goes, and a conversation or page of a project workspace gets that workspace's id as its `project`. Pages are keyed by `owner, page` from then on.
3. `workspaces`, `workspace_states` and `workspace_routes` are dropped. Project state documents and per-workspace routes are not carried over.

Then a table whose schema differs from the current one only by optional
fields added or removed (or `messages` gaining `blocks`) is remade with the
current schema: rows keep every field the schema still has. This is how
`conversations` lost its old `activity` field.

### Library and settings

- `artifacts`: `artifact` (id), `type` (`html`, `react`, `svg`, `mermaid`, `markdown`, `code` or `text`), `title`, `language` (of a `code` artifact; nil otherwise), `content` (text), `conversation` and `message` (where it was made; nil when a person made it), `project`, `created`, `updated`. The worker's artifact tool is not ported yet.
- `pages`: the account's documents, which Paper shows and edits (PAGES.md, PAPER.md). `parent` (nil at the top), `title`, `icon`, `section` (nil when empty), `blocks` (typed blocks, PAGES.md, The typed form), `order` (position among siblings, ascending), `project`, `version`, `changedBy`, `legacyBlocks`, `created`, `updated`.
- `work_folders`: `path`, `device` (the computer the folder is on; nil for the server). A conversation's own folder and computer are `conversations.folder` and `device`; its `kind` (`chat` or `work`) says whether it acts in them (Where a conversation works).
- `preferences`: the model new conversations start with is `homeModel`; `titleModel`, `fallbackModel` and `backgroundModel` serve every conversation. `personality` is the account's voice (Personality); `loginAffinity` and `loginRetry` (Model logins). `avatar` is the account's own picture: the id of a file in its file store (`files/<owner>/<avatar>`, Files), whose bytes the app stores with `PUT /files/<file>` first; nil shows the account's initials. In `harmony-preferences-save` a nil `avatar` keeps the stored one (an app built before pictures never sends it), an empty one removes it, and any other must be a single key segment.

#### Background and fallback models

`backgroundModel` is the model background jobs run on: the memory
librarian's jobs (mining, folding, revising, revoicing) and history
compaction's summaries. `fallbackModel` stands in for any background or
title job whose model fails: a job that fails on its model, for any reason
but cancellation, runs once more on `fallbackModel` when that is set and is a
different model, and the warning says so. Compaction tries `backgroundModel`,
then `fallbackModel`, then the reply's own model; naming tries `titleModel`,
then `fallbackModel`, then the reply's model. A route that does not resolve is
skipped as if it failed.

A reply does not stop when its own model fails. A transient failure (a
timeout, a 5xx, a rate limit) is retried with backoff; a login that is out of
usage (`429` of kind `model_login`) is not retried, since it stays out for
hours. When the failure is final, or retries run out, the same history goes to
the owner's `fallbackModel`, then `backgroundModel`, skipping a route that does
not resolve or is the model already in use, and the reply carries on there
without its reasoning effort. The person sees a retry notice naming the
model. A bad request (`400`, `413`, `422`) does not move on, since the next
model would fail the same way. The reply fails only when every model has.
- `conversation_contexts`: `prompt` (tokens, cached ones included), `output`, `route` (the model of the call), `at`.

### Accounts

Spend is in micro-dollars (millionths of a dollar).

- `accounts`: `tier` (a plan id: `free`, `pro`, `max5x`, `max10x`, `max20x`, `owner`, or one in `plans`), `grants` and `revokes` (entitlement names on top of and taken from the plan, in full form such as `com.harmony.ai.web_search`), `boost` (percent of the plan's limits; 100 is the plan as is), `created`, `blocked`, `enforce` (limits apply to an account that is exempt by default), `usage` (`fiveHourStart`, `fiveHourUsed`, `weeklyStart`, `weeklyUsed`: the two rolling windows; a start of 0 means no window is open) and `spend` (`monthStart`, `monthUsed`, `total`), `serverOwner` (true for the server's owner; nil otherwise).
- `plans`: `plan`, `name`, `fiveHour` and `weekly` (spend allowed per window; negative is unlimited), `entitlements`, `storage` (bytes; negative is unlimited; nil means the built-in plan's). A plan with no row is the built-in plan of that id.
- `default_models`: `scope` (`default` for everyone, a plan id, `owner`, `background`, `background.<plan id>` or `background.owner`) and `route`.
- `subscriptions` (`owner`): the account's App Store subscription: `plan`, `product`, `original` (the original transaction id), `expires`, `revoked` (ms; 0 when not), `environment` (`Production`, `Sandbox` or `Xcode`), `appAccountToken` (a random UUID made once per account, which the app passes with every purchase so a transaction names its account), `updated`.

An account with no row is on the `free` plan; the first write about it
makes the row. The plan in effect is the active subscription's (`expires`
in the future and `revoked` 0) while the account's `tier` is `free`, else
`tier`.

The owner is the account whose row has `serverOwner` true. At start, when
`HARMONY_OWNER` is set, the server sets it on that account's row
(`harmony-account-owner`, making the row on the `max20x` plan when there
is none) and clears it on any other. The owner may change its own plan,
entitlement overrides and `enforce` from the apps' developer page; no other
account may.

#### Spend and the plan's windows

Every model response is priced at the model's list price (input, output,
cache read and cache write per token; a model with no known price costs $3
in and $15 out per million tokens) and
counted in the account's `spend`: `monthUsed` for the calendar month (UTC)
that `monthStart` begins, and `total`. Spend counts every response,
whatever login served it, so it can be looked at; it limits nothing.

List prices come from models.dev (`https://models.dev/api.json`, read as
JSON at this provider boundary), which the server reads at start and every
hour, keeping the last table when a read fails (retried after five
minutes). A route's price is the one models.dev lists under the route's
service (`anthropic`, `openai`, `openrouter`, `nvidia`) for its remote id.
Anthropic reports input without cached tokens; for the other services,
cached reads and writes are taken out of the reported input before it is
priced. A reply's cost reaches the account with `harmony-reply-finish`,
which adds it in the same write that settles the reply; a reply that
failed or was stopped is not charged.

The plan's windows count only responses Harmony served (Harmony-served
models): `fiveHour` and `weekly` in `usage`, each opened by the first
counted response after the last one closed (five hours and seven days
long), every counted response adding its price to both. Before a reply
on a Harmony-served model starts, it fails with "Weekly usage limit
reached. Resets in <time>." or "Session usage limit reached. Resets in
<time>." when the window's used spend is at or over the plan's limit times
`boost` / 100 (negative limits never block). The owner is exempt unless
`enforce` is set.

#### Harmony-served models

Harmony holds one login of its own: an OpenRouter key in the server's
`HARMONY_OPENROUTER_KEY`. Through it, Harmony serves every account the
OpenRouter models whose list prices are all zero (the `:free` models).
The server publishes `harmonyServes` on the `openRouter` provider when the
key is set; `harmony-models` then lists the `:free` models to an account
with no OpenRouter login as available. An account's own OpenRouter login
serves them instead when the account has one. A Harmony-served reply also
needs `models.free` in the account's entitlements, else it fails with
"Your plan doesn't include free models.". Harmony-served requests go from the server
directly, not through a tunnel.

#### Mock model

For testing the whole reply flow without spending a model: when the
server's `HARMONY_MOCK_MODELS` is set, the catalog has a provider `custom`
named "Mock" with one model, `mock` ("Mock"), available to every account
with no login, not counted in usage (it has no prices) and needing no
entitlement. Its requests are OpenAI chat completions sent to
`https://mock.ai.invalid/v1`, answered inside the server by the AI SDK's
`MockModelTransport`, never the network, as a stream:

- a reasoning delta, then the reply in a few text deltas;
- when the request offers tools and its last message is not a tool result,
  instead of text one tool call with arguments built from the tool's JSON
  schema (each required property: its first `enum` value, else `"mock"`,
  `1`, `true`, `[]`, or an object built the same way). A user message
  containing `tool:<name>` picks that tool; otherwise the first offered;
- after a tool result, a final text reply saying how long the result was;
- usage counted from the request's and reply's sizes (a token per four
  bytes).

#### Entitlements

What a plan allows, by name (written in full; a short name such as
`memory` reads as `com.harmony.ai.memory`): `memory`, `web_search`,
`artifacts`, `file_attachments`, `voice_input`, `image_input` (images the
person sends are shown to the model), `work_mode`, `machine_tunnel`,
`cloud_vm`, `image_generation`, `multi_accounts`, `background_models`,
`memory_backfill`, `developer_tools`, `developer_ui_available`,
`host_machine`, `context_export`, and the model price classes `models.free`, `models.cheap`,
`models.medium`, `models.high`, `models.premium`. An account has its
plan's entitlements plus `grants`, minus `revokes`; the owner has every
one.

A model's class comes from its list price: free (zero), then up to the
prices of Claude Haiku, Sonnet and Opus (cheap, medium, high), then
premium. The classes limit only Harmony-served models; a model served by
the account's own login is never limited by its class. A feature the
account is not entitled to is hidden in the apps and refused by the
server: the mutation or tool fails with "Your plan doesn't include
<feature>.".

Built-in plans (dollars are what the subscription brings in after the App
Store's 15% and a 20% margin: weekly = monthly × 0.85 × 0.8 × 12 / 52;
five hours = a quarter of the week):

| Plan | Price a month | Five hours | Weekly | Storage | Entitlements |
| --- | --- | --- | --- | --- | --- |
| `free` Free | — | $0.25 | $1 | none | memory, artifacts, voice_input, models.free |
| `pro` Pro | $19 | from $19 | from $19 | 20 GB | free's, web_search, file_attachments, image_input, image_generation, models.cheap, models.medium, models.high |
| `max5x` Max 5x | $99 | from $99 | from $99 | 100 GB | pro's, work_mode |
| `max10x` Max 10x | $199 | from $199 | from $199 | 200 GB | max5x's, machine_tunnel, cloud_vm, models.premium |
| `max20x` Max 20x (not sold) | $398 | from $398 | from $398 | 400 GB | max10x's |

#### App Store subscriptions

Plans are sold as auto-renewing StoreKit 2 subscriptions whose product id
is `<bundle id>.<plan>.<period>` (plans `pro`, `max5x`, `max10x`). The
app buys with the account's `appAccountToken` and sends each verified
transaction (its JWS) with `harmony-subscription-apply`. The server checks
the JWS chain up to Apple Root CA - G3 (Xcode-signed test purchases only
when `HARMONY_APPLE_XCODE_TESTING` is 1), that its bundle id is one of
`HARMONY_APPLE_BUNDLE_IDS`, and that its token or original transaction
names the calling account, then writes `subscriptions`. App Store Server
Notifications V2 reach `POST /apple/notifications` on the server's HTTP
side and update the row the same way, by token or original transaction.
A newer transaction for another original id replaces the row only when it
expires later or the current one is revoked.

#### What the apps show

Settings > Usage and limits: the plan's name and, for Harmony-served
models, each window's share used and when it resets ("No limit" for a
negative limit), then each model login's own windows. Spend in dollars
shows only to the owner.

### Model logins

Every account brings its own model subscriptions and API credentials; the
server holds no login of its own beyond Harmony's OpenRouter key for
Harmony-served models (Accounts), and no account uses another's. Imported logins: the Claude login
the server held before per-account logins moves to its owner once, at
start, when `HARMONY_OWNER` and `HARMONY_IMPORT_CLAUDE_REFRESH` (its newest
refresh token) are set and the owner has no Claude login; the server
refreshes it and saves it as a sign-in would (`order` 0). An account with no login for a
provider cannot use that provider's models: `harmony-models` marks them
unavailable for it, and a reply that names one fails until a matching login
is linked in Settings.

Providers: `claude` (a Claude subscription, through Claude Code's OAuth
client on the Messages API), `openai` (a ChatGPT plan, through OpenAI's
Sign in with ChatGPT for open-source apps on `https://api.openai.com/v1`,
Responses with `store: false` and `stream: true`), `nvidiaNIM` (an NVIDIA
API Catalog key, through the OpenAI-compatible chat-completions API at
`https://integrate.api.nvidia.com/v1`), and `openRouter` (an OpenRouter API
key, through OpenRouter's API at `https://openrouter.ai/api/v1`). Apps show
them as "Claude", "OpenAI", "NVIDIA NIM" and "OpenRouter". An OpenRouter
login is added like a NIM key. The curated Nemotron 3 Super and Ultra models have direct
NIM routes; their existing OpenRouter routes remain available separately.

**Devin** (`devin`, shown as "Devin") is a Devin subscription, through the
Windsurf/Codeium language server's Connect RPC at
`https://server.codeium.com` (`exa.api_server_pb.ApiServerService`:
`GetChatMessage`, a server stream, for replies; `GetCascadeModelConfigs`
for the models it serves; `GetUserStatus` for quota), hand-written
protobuf in the private `swift-packages/ai-subscriptions-internal`
(`DevinBackend`, `DevinSession`; never published, unlike the public
`ai-subscriptions`), auth `Basic <token>-<token>` with the person's
`devin-session-token$…`. It is an unofficial internal surface, allowed for personal use under Devin's terms,
so it is offered **only to Alight Accounts with the `internal-developer`
program** and never to anyone else:

- `harmony-models` lists the `devin` provider only to an account whose
  `account_programs` holds `internal-developer`; to every other account it
  does not exist (not "unavailable": absent).
- `harmony-model-login-key` with `provider` `devin` (the session token,
  pasted like a NIM key; its label is the Devin account's email, read with
  `GetUserStatus` before it is saved) is refused without the program:
  "Devin is available only to Alight internal developers."
- Every reply routed to a `devin` login checks `account_programs` again
  when it starts; an account that lost the program keeps its login row,
  which serves nothing until the program is back.
- Served models come from `GetCascadeModelConfigs`; quota windows from
  `GetUserStatus` (`windows`: `name` the plan's credit pool, `used` percent
  of its credits, `resets` the cycle end).

Served models: when the server starts and every hour after, it asks each
login which models it serves, through the provider's model-list endpoint
called with that login's own credentials, and keeps the listed ids on the
login (`served`). Each catalog model is then matched against a login's list:

1. When the model has a remote id for the login's provider, the login
   serves it when that id is listed.
2. Otherwise its raw id is built from its identity, `family-version`, then
   `-variant` when it has one, lowercase (GLM-5.3 Flash: `glm-5.3-flash`),
   and the login serves it when a listed id equals that raw id once any
   vendor prefix before the last `/` is dropped (`z-ai/glm-5.3-flash`). The
   route then uses the listed id.
3. Otherwise the login does not serve it.

A login whose list was never fetched trusts the catalog's routes. A list
that cannot be fetched keeps the login's last list, and the error is logged
with its text. `harmony-models` marks a model unavailable for an account
when no login of the account serves it, and a reply never routes a model
through a login that does not serve it.

- `model_logins`: `login` (random id), `provider`, `email` (shown to tell
  logins apart; for NIM, this is the optional key label), `order` (rotation
  order, lowest first), `access` (OAuth token for Claude/OpenAI or API key for
  NIM), `refresh` (OAuth token, rotated on every refresh; empty for NIM),
  `expires` (ms; `Int64.max` for a NIM key),
  `client` (`openai`: the client id OpenAI issued at registration, reused
  for later sign-ins; nil for `claude` and `nvidiaNIM`), `idToken` (`openai`: the last ID
  token, sent as `id_token_hint` when signing in again), `windows` (`name`,
  `used` percent, `resets` ms, `minutes`), `limited` (ms until which the
  login is out of usage, from a limit error; nil when it is not),
  `quotaUpdated`, `served` (the model ids the login's provider listed for
  it at the last successful list; nil before the first),
  `servedUpdated` (ms of that list; nil before the first), `created`,
  `updated`. A sign-in that finds the same
  provider and email again replaces that login's tokens and keeps its id and
  order. Adding an identical NIM key updates its label and keeps its id and
  order; API keys are not returned by `harmony-model-logins`.
- `model_login_requests`: `request` (the app's id), `provider`, `port` (the
  app's loopback callback port), `state` (`starting`, `open`, `exchanging`,
  `linked`, `failed`), `url` (the authorize URL, once `open`), `error`,
  `login` (once `linked`), `created`; server-only fields `verifier`
  (PKCE), `oauthState`, `nonce`, `code`, `client`. A request older than ten
  minutes is deleted.

A sign-in:

1. The app opens a loopback listener (`claude`: `localhost:54545`,
   `/callback`, the redirect Claude Code's client allows; `openai`:
   `127.0.0.1` on any free port, `/auth/callback`) and calls
   `harmony-model-login-start` with a new request id, the provider and the
   port.
2. The server's login worker makes the PKCE verifier (S256), state and
   nonce and writes the authorize URL, setting `open`:
   - `claude`: `https://claude.ai/oauth/authorize` with `code=true`,
     `client_id` (Claude Code's), `response_type=code`, `redirect_uri`,
     `scope=org:create_api_key user:profile user:inference
     user:sessions:claude_code user:mcp_servers user:file_upload`, the
     challenge and `state`.
   - `openai`: `https://auth.openai.com/api/accounts/authorize` with
     `client_id=dynamic_agent_client` and `agent_name_hint=Harmony`,
     `response_type=code`, `redirect_uri`, `scope=openid profile email
     offline_access resource.invoke chatgpt.tokens.use.direct`,
     `resource=https://api.openai.com/v1`, the challenge, `state`, `nonce`
     and `ext_agent_host_id` (the server's `urn:uuid:` host id, made once
     and kept in `openai-host-id` in the data directory).
3. The app opens the URL in a web authentication session. The browser
   comes back to the listener, which answers a page saying to return to
   Harmony; the app closes the session and calls
   `harmony-model-login-finish` with the request, `code`, `state` and, for
   `openai`, the `client_id` the callback carries. A callback with `error`
   finishes the request as `failed`.
4. The worker checks `state`, then exchanges the code (`exchanging`):
   - `claude`: JSON `authorization_code` grant to
     `https://platform.claude.com/v1/oauth/token` with `code` (before any
     `#`), `state`, `client_id`, `redirect_uri` and `code_verifier`; the
     email is `account.email_address`.
   - `openai`: form `authorization_code` grant to
     `https://auth.openai.com/api/accounts/oauth/token` with the issued
     `client_id` (never `dynamic_agent_client`; a callback without one
     fails), `code`, `code_verifier`, `redirect_uri` and `resource`. The ID
     token's RS256 signature must verify against
     `https://auth.openai.com/.well-known/jwks.json`, with `iss`
     `https://auth.openai.com`, `aud` the issued client id, an unexpired
     `exp` and the request's `nonce`; the granted scopes must include
     `chatgpt.tokens.use.direct`. The email is the ID token's `email`.
5. It saves the login (`linked`, `login` set) or the reason (`failed`) and
   clears the secret fields.

NVIDIA NIM uses a separate API-key flow. The app calls
`harmony-model-login-key` with `apiKey`, an optional label and the current
time. The mutation stores the key in `model_logins.access`, scoped to the
account; the `harmony-model-logins` query returns only the public login
fields. Requests routed to `nvidiaNIM` replace the backend's sentinel key
with the selected account key. A NIM `429` marks that key unavailable for an
hour so another linked NIM key can be tried.

Which login a request uses:

- Replies, titles and memory jobs run for one account; every request they
  make uses that account's logins of the model's provider.
- A conversation records the login each provider served it with
  (`conversations.logins`: `provider`, `login`).
- `preferences.loginAffinity` lists the providers whose conversations stay
  on the login they started on (nil means `openai` only: OpenAI treats one
  thread spread over several plans as abuse). For those, a conversation with
  a recorded login uses only that login; when it is out of usage the reply
  fails with "This conversation stays on <email>, which is out of usage
  until <reset>." A conversation whose recorded login was removed starts
  over on the rotation.
- Otherwise the first login by `order` that is not out of usage serves it:
  not `limited` past now and no window at 100% or more before its reset.
- `preferences.loginRetry` lists the providers whose request, when it fails
  with a login's failure such as a rate limit, is tried again with the
  provider's next login (nil means every provider). For a provider not in
  it, the failure answers the reply. It is set per provider in Settings,
  like `loginAffinity`, so a provider that comes to treat retries across
  logins as abuse can be turned off.
  When a response is a usage-limit error (status 429 from `claude`;
  `subscription_sharing_usage_limit_exceeded` or
  `subscription_sharing_usage_unavailable` from `openai`, also inside a
  `response.failed` event), the login is marked `limited` until its fullest
  window resets (or one hour when unknown), and, if no output has streamed
  yet, the request is retried on the next login.
- After every response the server reads the login's usage headers (`claude`:
  `anthropic-ratelimit-unified-<window>-utilization` as a fraction and
  `-reset` in seconds; `openai`: `x-codex-primary|secondary-used-percent`,
  `-window-minutes`, `-reset-at` or `-reset-after-seconds`, when present)
  and saves the windows when they changed.

### Tunnel

Work's tools can run on the person's own computer instead of the server. The
computer runs `harmony-tunnel`, an agent that is a replica like the apps: it
signs in over the same QUIC sync, subscribes to the calls sent to it, runs
each and writes the answer back. There is no relay and no other channel.

Setting up a Mac: the Mac app's Settings > Tunnel explains what the agent can
do and asks before anything changes. On approval the app makes a device id
and a 32-byte random key, saves the device with `harmony-tunnel-device-save`
(only the SHA-256 of the key's 32 bytes, base64url, is stored as `keyHash`; the
key itself travels as unpadded base64url), writes the
agent's credentials (`owner`, `device`, `key`, the server's host and port) to
`~/Library/Application Support/Harmony/tunnel-device.plist` (mode 0600), and
registers the agent with `SMAppService` as a launch agent bundled in the app
(`Contents/Library/LaunchAgents/ai.sunday.harmony.tunnel.plist`, program
`Contents/MacOS/harmony-tunnel`, `RunAtLoad`, `KeepAlive`). macOS may ask the
person to allow it in System Settings > Login Items; the app opens that pane
when it does. From then on the agent starts at login and runs whether the app
is open or not. Turning the tunnel off unregisters the agent, deletes the
device and its credentials file.

The agent signs in with the text `tunnel:<owner>:<device>:<key>`; the server
accepts it when that device exists for that owner and the key's SHA-256
matches `keyHash`, and the identity is the owner. It reads its credentials
again before every session, writes `seen` with `harmony-tunnel-seen` every 20
seconds, and keeps reconnecting with the connection's backoff. A call it
finds `running` that it did not start (it restarted meanwhile) it answers
"The computer's tunnel restarted while this ran; it may not have finished."

- `tunnel_devices`: `device` (the app's id), `name` (the computer's name),
  `platform` (`macOS`, `linux`, `windows`), `keyHash`, `seen` (ms of the
  last `harmony-tunnel-seen`; nil before the first), `created`. Its
  **machine id** (PLUGIN_ARCHITECTURE.md, Calls on another machine) is six
  lowercase letters and digits derived from `device` (FNV-1a 64 of its
  UTF-8, in base 36, the last six digits), so every replica computes the
  same one and devices saved before machine ids have one. A device is
  online while `seen` is under 60 seconds old. `hostTools` and
  `missingTools` (migration 15, `tunnel-host-tools`) are the installed
  Apps' declared host tools the computer has and lacks, from its last
  heartbeat; nil before an agent that reports them (PLUGIN_ARCHITECTURE.md,
  Required host tools).
- `tunnel_calls`: `call` (random id), `device`, `conversation`, `input` (the
  tool, Swift `script`, optional V4A `patch`, optional `timeout`, optional
  `patches` with `path`, `find`, `replace`, and expected occurrence count, and
  a `bash` call's shell `command`, BASH_MODE.md), `folder` (the Work folder's
  path the call runs in), `state` (`queued`, `running`, `done`,
  `cancelled`), `output` (text, at most 4,000 characters: the first and last 2,000 with
  a line saying how much was cut between them; Cairn's long answers come in
  pages instead),
  `loaded` (the HSR tools the script loaded with `HSR.loadTools`, as called;
  the agent takes their marker lines out of `output`; nil when none), `created`,
  `updated`. When a call is `done` with `loaded`, the worker adds those names
  to the conversation's `loadedTools` (`harmony-conversation-loaded-tools`). A call left 24 hours after it ended is deleted by the worker.
  The same pass, which also runs once when the worker starts, deletes every
  call that no longer reads as a call (such as one with a tool that no longer
  exists): such a row would break the device's whole list of calls.

The tools, given to a reply only when its conversation's `kind` is `work`, its
`device` is a computer (not Cloud), and a `work_folders` row of the owner on
that `device` has the conversation's `folder` as its `path` (Where a
conversation works):

| Tool | Does on the computer |
| --- | --- |
| `run_script` | Compiles a Swift script without optimizations and runs it in the local WASM runtime with the selected Work folder as its only filesystem capability |
| `patch_and_run_script` | Applies exact find/replace edits to the conversation's previous script (its latest script call's, which keeps the patched script) and runs it again; never edits files |
| `run_monitor_script` | Starts a script as a background monitor, with a required `maxSeconds` from 1 to 1,800 |
| `patch_and_run_monitor_script` | Patches the previous monitor script and starts it again with a new `maxSeconds` |
| `apply_patch_v4a` | No longer offered (scripts call `ApplyPatchV4A.apply`); stored calls keep it, and the tunnel answers one that still arrives with where V4A went |

A conversation with experimental bash mode on also gets the `bash` tool,
whose commands are tunnel calls with tool `bash` run by the agent with
`/bin/bash -c` in the Work folder; it waits for its call to end instead of
becoming a job, and is not a script call ([`BASH_MODE.md`](BASH_MODE.md)).

The script API provides the file and text-edit operations formerly exposed as
separate tools. Scripts cannot start arbitrary processes or a shell. App
plugins and the built-in HSRSwift, HSRCargo and HSRCairn capabilities are loaded
on demand through the versioned HSR plugin ABI. See
[`PLUGIN_ARCHITECTURE.md`](PLUGIN_ARCHITECTURE.md).

A **forwarded call** (PLUGIN_ARCHITECTURE.md, Calls on another machine) is
a call with tool `host_call` and `input.request` (the HSR host request:
plugin, component, operation, payload, App) instead of a script. A
computer's tunnel agent or an App's host adds it with
`harmony-tunnel-relay` (`call`, made by the caller, `machine`,
`conversation` or nil, `request`, `timeout`, `at`), which answers
"<name> is offline." for an offline machine and refuses a machine of
another account; the target's agent runs the request through its HSR host,
as a script's call, in the conversation's Work folder on that computer (none
when the conversation has none there) and finishes the call with the HSR
answer (its JSON bytes, base64) as its `output`, which is not cut. The
caller follows the row with `harmony-tunnel-call` until it is `done`, and
after its timeout plus 60 seconds stops and answers
"<machine> did not answer.".

A tool call: the worker checks the device is online (else it answers "The
computer is offline. Open Harmony on it, or check that its tunnel is on."),
adds a `queued` call with `harmony-tunnel-call-start`, and waits for it to be
`done`. The agent claims it with `harmony-tunnel-call-claim` (`running`), runs
it and answers with `harmony-tunnel-call-finish`. When the reply is stopped
while the worker waits, the worker cancels the call
(`harmony-tunnel-call-cancel`, `cancelled`); the agent stops what it runs for
it.

**Background jobs.** The worker waits at most 30 seconds. A call still
running then becomes a **job**: the tool answers "Still running after 30
seconds, now in the background as job `<job>`.", the output so far, and how
to follow it; the call keeps running and the reply goes on (the model may run
other scripts meanwhile). `<job>` is the first 8 characters of the call's id.
While a call runs, the agent streams its live output, what the script prints
and the output of every host process its App plugins run as it comes, with
`harmony-tunnel-call-progress` at most once a second: `output` then holds the
live output's last 16,000 characters. `harmony-tunnel-call-finish` replaces
it with the script's own output (at most 4,000 characters, as above). Two
more tools follow jobs, both for jobs of the reply's conversation:

| Tool | Does |
| --- | --- |
| `wait_script` | Waits until job `job` ends or `seconds` pass (15 by default, 1 to 120), then answers its final output, or "still running" with the seconds since it started and the live output's last 3,000 characters |
| `stop_script` | Cancels job `job` (`harmony-tunnel-call-cancel`) and answers its live output's last 3,000 characters |

A job that has not ended within its timeout plus 60 seconds is cancelled by
the next `wait_script` on it and answered "The computer did not answer in
time."; a job nobody waits on is left to the agent, which stops a script at
its timeout. Jobs outlive the reply that started them: a later reply in the
conversation can wait on them.

**Monitor scripts.** A monitor starts as a job immediately, so the model
continues while it runs. Its printed lines become `monitor-output` events;
its completion, failure, timeout or stop becomes a `monitor-ended` event.
Output does not wake an idle conversation; an ending does. The computer
sends complete lines with progress and flushes the final partial line before
finishing. A batch stays pending until acknowledged; its sequence is stored
as `tunnel_calls.monitorSequence`, so a retry cannot deliver it twice. The
conversation keeps the newest 8,000 characters of adjacent waiting output
from one monitor. Tasks shows the monitor's elapsed and maximum time and a
stop button.

**Automatic Work folder sync.** The account's optional
`autoSyncWorkspaces` preference defaults to off (migration 18). After a
completed top-level Work reply, the worker queues a sync on its selected
computer only when no reply, steering message, script or sub-agent is
waiting or running. The computer rechecks before claiming it; new work
prevents the sync. The installed Cairn or Git App performs `cairn sync` or
`git pull --ff-only`. Its result is a quiet `workspace-sync` event; an
offline computer, conflict or failed command is shown as a failure, with
the reason.

The apps show a Work conversation's jobs the way they run: while any runs,
they count in "N running tasks" above the composer (Sub-agents), whose
**Tasks** sheet lists the running ones (each its description,
"Script", how long it has run, and a stop button) over the finished ones. A job opens as its script
with its output streaming live (`harmony-tunnel-call`), as does the tool
call that started it. Stopping one is `harmony-tunnel-job-stop`.

#### Model requests through the tunnel

Every model request made with an account's model logins, subscriptions and
API keys alike, leaves from one of that account's own computers, never from
the server's address: many accounts' subscriptions coming from one server
address looks like abuse to the providers. The tunnel is mandatory for model
logins.

- The server stays authoritative: it decides each request (the model, the
  prompt, the login by rotation and affinity) and receives the answer
  streamed back, which it writes into the conversation as today.
- The computer's agent makes the connection to the provider and refreshes
  the login's tokens itself; it streams the provider's answer back to the
  server as it arrives.
- Model traffic between the server and the agent goes over a dedicated QUIC
  stream, not through sync rows. This is the one exception to "apps and
  server talk only through KwiftDB sync".
- When none of the account's computers is online, the reply fails and says
  why: "Your computer is offline: model requests go through it. Open Harmony
  on it, or check its tunnel."
- Model lists for served models (Model logins) are fetched the same way.
- The logins' tokens stay in `model_logins` on the server. The agent reads
  them through its replica, refreshes a login when its token expires or the
  provider answers 401, and writes the new tokens back with
  `harmony-model-login-save`.
- The computer used is the account's online one seen most recently. When a
  request fails there with a login's failure, such as a provider's rate
  limit, it is tried again on every other online computer of the account,
  then with the next login when the provider is in `preferences.loginRetry`
  (Model logins).
- The agent dials the server: it keeps an outbound QUIC connection open, as
  sync does, and the server sends model requests down it, so a computer
  behind any home network works.
- The stream carries the provider's raw HTTP response back (status, headers,
  then the body bytes as they arrive); the server decodes it with the AI SDK
  as it does today.

### Feedback reports

Shaking an iPhone or iPad opens the feedback sheet in every build,
production included: a translucent glass sheet over the app, with a
screenshot of the app taken as the device was shaken. The person picks a
problem or an idea, writes what happened, can look at the screenshot or
leave it out, and can add any number of images from Photos; each picture
opens whole and can be removed. Internal (debug) builds add a severity menu
for problems:
minor, moderate, major or critical.

Each picture is uploaded first as a file (Moving bytes), in order; then
`harmony-feedback-send` (`FeedbackReportSave`: `report`, `kind` `bug` or
`idea`, `text`, `screenshot?` the first picture's file store key,
`additionalScreenshots?` the others' keys in order, `device`, `system`, `app`,
`screen`, `conversation?`, `severity?` 1–4, internal builds only, `at`) stores a row in
`feedback_reports` (primary key `owner`, `report`) and writes a
`harmony.feedback` line to the server's log. A report needs text or a
picture; sending the same `report` twice keeps the first. Reports from
before migration 17 have at most `screenshot`. The apps read
no reports; `harmony-feedback-reports` answers the caller's own, newest
first, each with its resolution, for `harmony get feedback` (CLI.md, Data).

Resolving a report adds a row to the server-only table
`feedback_resolutions` (`owner`, `report`, `note`, `resolved` ms; primary
key `owner`, `report`), a table of its own so `feedback_reports` stays as
it is: `harmony-feedback-resolve` (`FeedbackResolve`: `report`, `note`,
`at`) refuses a report the caller does not have and replaces an earlier
resolution of the same report.

### App functions

An App's details list only its ungrouped functions, with `functionCount`,
the total, and each group's `functionCount`: an App with groups (AWS has
about 19,800 functions) never sends them all with its details. Every
function of every published version is a row of the shared table
`app_functions` (`app`, `version`, `function`, `group` (empty for an
ungrouped one), `header`, `description`, `access`, `order`; primary key
`app, version, function`), filled when harmonyd publishes the version from
the publication's `functions` (the CLI's `harmony app publish` sends them
all, server-side only). `harmony-app-functions` (`AppFunctionsQuery`:
`app`, optional `version` (the published one when nil), `group` (empty for
the ungrouped functions, nil for all), `search` words, `after` cursor)
answers `AppFunctionsPage`: at most 100 functions in the App's order, the
cursor of the `next` page and the `total` matching. The Apps page reads a
group's functions with it as the list scrolls; the CLI has `harmony app
functions <app> [--group] [--search] [--after]`; the Work prompt reads a
loaded group's functions from the table. Migration 13 moved what was
stored before.

### Publishers

Every App has a publisher. Its stored details name only the publisher's id
(`harmony`, under the key `developer`); the name people read, "By Harmony",
is the publisher's own,
in the shared table `publishers` (`publisher`, `name`, `members` account
ids, `updated` ms; primary key `publisher`). Renaming a publisher renames
it on every App it publishes at once, with no App republished.

`harmony-apps` answers each listing with `publisherName` and whether the
caller may rename it (`canRenamePublisher`). `harmony-publisher-rename`
(`PublisherRename`: `publisher`, `name` 1–60 characters, `at`) is allowed
to the publisher's `members` and the server's owner; the App's page offers
it on its "By …" line, and the CLI has `harmony publisher rename`.
Migration 11 adds `harmony`, named Harmony, and moves Harmony's Apps off
the name "Sunday" they were packaged with.

A package never names its publisher; the publishing account does. A
publication (`<data>/apps/<app>.app`, PLUGIN_ARCHITECTURE.md, The Apps page)
carries `publisher`, the publisher it is published as (nil: the publishing
account's one publisher), and `publishedBy`, the account the server
identified the publishing CLI's sign-in as (`harmony-account` answers the
caller's `owner`). harmonyd publishes it only when that account is one of
the publisher's `members`, and writes the publisher into its details; a
refused publication is logged and leaves its App as it was. A publication
written before this names neither: it is the server owner's
(`HARMONY_OWNER`), published as its details' publisher.
`harmony-publisher-members` (`PublisherMembers`: `publisher`, `add` and
`remove` account ids, `at`) changes the members; it is allowed to the
publisher's members and the server's owner, and never leaves a publisher
with members empty. The CLI has `harmony publisher members <publisher>
[--add <account>] [--remove <account>] [--add-me]`. Verifying publishers'
display names is not built.

### Device logs

A debug build of an app sends every line its loggers write to the server, so
what a phone did can be read in the server's log. The app's swift-log handler
prints each line and queues it; once a second the queued lines (at most 500)
go up with `harmony-device-log`, and lines that cannot be sent wait for the
next try (the app keeps the newest 5,000). Each line's `entry` is the app's
launch time followed by its number in that run, so a device's lines sort in
the order it logged them.

The server reads `device_logs` once a second, writes each line to its log at
the line's level under the label `device.<device>` (`ios` or `mac`), with
the owner and the app logger's label, and deletes the lines with
`harmony-device-logs-printed`. Release builds send nothing.

### Context export

For seeing exactly why the model answers as it does, an account entitled
`context_export` can record its requests: everything a reply sends to the
provider, written out as Markdown on the server. `harmony-recording-start`
begins a session — refused without the entitlement ("Your plan doesn't
include context export.") — and `harmony-recording-stop` ends it, which an
account can always do. While
the account's `recordings` row has `started` set, every model request one of
its replies makes — a sub-agent's included — is written as one Markdown
file: the instructions in full, the tools with their schemas, the whole
message history with its reasoning blocks (their signatures noted, images
and files by type and size) and the request's parameters (model, reasoning
effort, token limits, cache key).

- `recordings`: `owner`; `started` (when the current session began, 0 when
  not recording), `session` (the current or last session's id, nil before
  the first), `updated`.

Starting while a session is already recording keeps it; the mutation answers
the session's id either way, so a fresh session starts with a stop and a new
start.

The files are `<exports>/<owner>/<session>/<at>-<conversation>-r<round>.md`,
one per model request in the order written, `<at>` the request's time in
milliseconds, so a reply's rounds and the session's conversations read in
order. `<exports>` is `HARMONY_EXPORTS_DIRECTORY`, default `exports` inside
`HARMONY_DATA_DIRECTORY`. They are plain files for the operator to read on
the server: they are not in the database, they do not sync and the HTTP side
never serves them — they hold the account's whole context, memory included.
A write that fails is logged and the reply goes on: recording never fails a
reply. Whether a reply records is read when it starts; stopping mid-reply
does not cut its remaining rounds off, and starting mid-reply does not
record them.

### Context

After every model request the worker sets the conversation's
`contextTokens`, the tokens that request's context held as the provider
counted them (Anthropic: input plus cache reads and writes; the others:
input, which holds their cached part), `contextLimit`, the model's context
capacity, and `compactionTarget`, the separate threshold for summarizing
history (`harmony-conversation-context`). The apps' context ring shows
`contextTokens` over `compactionTarget`, so it is full when the history
compacts, and names `contextLimit` separately; without a target it shows
`contextTokens` over `contextLimit`.

**Compaction.** Once a request's context reaches the compaction target, the
history compacts before the next request: 350,000 tokens generally, 256,000
for GPT-5.6 Luna and GPT-6 Luna (they lose track past it), and at 2,000
messages whatever the tokens, for providers that report none. The model
context capacity remains separate and can be larger than this target. The
older messages become a summary, asked of the background model in the
owner's settings (`backgroundModel`), then on failure the fallback model
(`fallbackModel`), then the reply's own; the 16 newest messages stay as they are, from a user
message when one is among them. Within one long turn (a Work run's tool
rounds) they start at an assistant message, after a user note saying the
request and the work before it are in the summary. The summary quotes the
latest request, and says where work stands and which background jobs still run.

### Sub-agents

A Work reply can hand parts of its task to **sub-agents**: each is a Work
conversation of its own whose `parent` is the conversation that started it,
in the same Work folder. Sub-agents are not throwaway: their conversations
stay in history, but not in the person's lists (sidebar, Chat, Work,
projects, search): each is reached from its parent's Tasks sheet, so the
lists hold only conversations the person started. The main agent can steer one
at any time, while it works, after it ended, or after it was stopped (which
sends it its next message and starts its next reply).

Sub-agents are HSR functions, called from a Work script like any other; the
computer's connection, which acts for the conversation's owner, does each
with the owner's own functions (`harmony-send`, `harmony-stop`,
`harmony-subagents`, `harmony-models`):

| Function | Does |
| --- | --- |
| `HSR.agents.spawn(name:task:model:effort:)` | Starts a sub-agent named `name` on `task` (its first message) and answers its id, the first 8 characters of its conversation's id. Without `model` it runs on the conversation's own model (the home model when it has none); `model` is `provider/model` or what the person called it, resolved as `HSR.models(matching:)` finds it. Without `effort` it takes the conversation's own effort when its model has it, else its model's default. The function's description tells the model to set neither unless the person asked |
| `HSR.agents.wait(_:seconds:)` | Waits until the sub-agent is idle or `seconds` pass (30 by default, 1 to 300), then answers its state, its last reply (at most 4,000 characters, the first and last 2,000) and its failure, if any |
| `HSR.agents.message(_:_:interrupts:)` | Steers the sub-agent, whatever its state: an idle one gets its next message; a working one reads it immediately by default, or at its next step when `interrupts` is false |
| `HSR.agents.stop(_:)` | Stops a sub-agent's reply |
| `HSR.agents.list()` | Every sub-agent the conversation started, ended ones included: id, name, state |
| `HSR.models(matching:)` | At most 12 models the account can use, each `provider/model`, display name and the efforts it takes: with `matching`, the ones it names without the exact string (`ModelSearch`: its words, split also between letters and digits, looked for in each model's id and name with separators taken out; those holding every word first, shortest name first, else those holding the most), else the first 12 |
| `HSR.librarian.ask(_:)` | Asks the librarian in plain words and answers a small summary with at most five exact excerpts and their pages (Asking the librarian) |

`harmony-send` takes the new conversation's `parent` and refuses one that is
not the caller's Work conversation. A sub-agent's replies get the
`agent.subagent` prompt: it works for the main agent on the task it was
given, reports back with a short final answer (what it did, what it found,
what is left), and starts no sub-agents of its own unless its task asks it to.
Sub-agents run as replies do, each on its own, so the parent goes on while
they work; a script waiting on one is a background job like any other past
30 seconds.

**Reporting.** When a sub-agent's reply ends (completed, failed or
stopped), the worker reports it to the parent with `harmony-agent-report`:
"Sub-agent `<id>` (<name>) finished:" and its reply (at most 4,000
characters, the first and last 2,000), or "failed:" and why, or "was
stopped.". A report is a `subagent-report` event, not a message from the
person. A working parent takes it at its next step; an idle parent starts a
reply to a system message holding it.

**Conversation events.** A working conversation keeps events in
`conversations.events`, oldest first. The reply takes them before a model
request; a report or monitor event is labelled as an event, not a person's
turn. Events that arrive after the reply's last read are settled atomically
when it ends: waking events start a new reply, and non-waking output is shown
and waits for the next turn. The app shows events in compact rows separate
from tool calls; events arriving together share a row and open in a sheet.
Existing `steering` is still read for compatibility.

**Steering.** `harmony-steer` (`conversation`, `text`, `at`, optional
`message` and `interrupts`) queues a message event for a working reply.
By default a waiting script becomes a background job and `wait_script`
stops waiting so the model reads the message; `interrupts: false` waits for
the next step. Other tools finish normally. The composer sends immediately
or offers the next-step choice on long press. An idle conversation needs a
normal send instead.

**Tasks.** Every tool call is a task, as are background scripts and
sub-agents. The apps' "N running tasks" over a conversation's composer, in
blue, counts its running tool calls, its running scripts and its sub-agents
that are not idle (`harmony-subagents`); a script that runs as a background
job counts once, as the job. It opens **Tasks** as a blurred half sheet that
pulls up to full height: the running tasks over the finished ones (finished
tool calls newest first). A tool call opens as its input and result.
A sub-agent opens as its conversation, history and composer, inside the
sheet; the person can write to it there like to any conversation.

### Titles

A new conversation takes its first message's first 60 characters as its
title. Completed replies then name it (`ConversationTitleSchedule`), counting
the user messages on the reply's branch:

- the replies to the first and the second message name it at once;
- from the fifth message on, outside Work (`kind` not `work`), a reply names
  it once the person has stopped writing for two minutes: the worker waits,
  then titles only if the conversation is idle and that reply is still its
  active leaf. A message sent meanwhile hands the wait to its own reply;
- Work conversations keep the title of their second reply.

The person can also ask for a conversation's title again from any of its
menus: `harmony-conversation-retitle` (`command`, `conversation`, `at`) records
a `title` command for one of the caller's conversations, refused for a
conversation it does not have or a command id already used. The worker takes
it (marking it completed so it runs once) and names the conversation at once
from its active branch, its user messages joined and its last reply, replacing
whatever title it has, a rename included; the model order is the same, the
conversation's own model last.

The worker stores each title it writes in `generatedTitle`. When `title`
differs from it, the person renamed the conversation and no title is
generated again. A conversation without `generatedTitle` (one made before
this rule) takes only the first two.

Each naming asks the title model
(`preferences.titleModel`, else `fallbackModel`, else the reply's model)
for a title of two to five words, with no subtitle, over the last 2,000 characters of the
branch's user messages (joined, oldest first) and the first 2,000 of the reply (prompts
`title` and `title.prompt`). The answer's first line
is kept without quotes, Markdown marks or a final period, cut to 80 characters
plus `...` past 100; an empty answer or a moderation verdict is asked again, up
to three times, then the first-message title stays.
`harmony-conversation-title` writes it only while the conversation still has
the title the reply began with, so a rename made meanwhile wins.

### Streaming replies

The worker creates the assistant message with state `streaming` and two durable
streams, `harmony:<owner>:<message>:text` and `...:thinking`, and appends to them
through the worker's server-only mutations. Tool calls and results are written into the
message's `parts` as they happen. When the reply ends the worker writes the
final text and thinking into the row, marks it `sent` (or `failed`, keeping the
partial text) and completes the streams. A reply that fails is not kept:
the worker removes it, and the user message it answered too, unless other
replies still answer that message (a failed retry). The conversation keeps
the failure instead: `failure` holds why and `unsent` the removed message's
text and attachments, and the active leaf goes back to that message's parent
(nil leaves the conversation empty). Every device that opens the
conversation puts `unsent` back in the composer, unless the person is
typing there, and shows `failure` as a pill on it, with Retry (sending the
composer's message again, or, after a failed retry, answering the message
again) and Dismiss (`harmony-conversation-dismiss-failure`, which clears both
fields; the composer keeps its text). The next send clears both, and so does
a completed reply. The messages query inlines each
streaming message's stream content, so a replica that subscribes mid-reply sees
everything so far and every later chunk.

## Queries

| Name | Arguments | Answers |
| --- | --- | --- |
| `harmony-projects` | — | The caller's projects |
| `harmony-conversations` | — | Compatibility query returning the newest 50 conversations from the index |
| `harmony-conversation-page` | `after?` | Live cursor page of at most 50 conversation metadata rows; next cursor is the last emitted key if more rows exist |
| `harmony-conversation` | `conversation` | One conversation row; opened chats are persistently tracked by the device and individually resubscribed after app restarts |
| `harmony-project-items` | `project` | The project's 50 most recent conversations, artifacts and pages |
| `harmony-messages` | `conversation`, `latest?` | Every message of the conversation, with streaming content inlined; with `latest`, only the newest that many, oldest first. The apps keep that page (40) subscribed and in memory for every chat a list shows on screen (the sidebar, Work, Search, a project) and six rows on either side, plus the 25 most recent, so opening or scrolling to a chat never waits |
| `harmony-command` | `command` | One command and its state |
| `harmony-preferences` | — | The caller's preferences, or defaults |
| `harmony-models` | — | The provider catalog; models within each provider are sent newest version first, in catalog order for equal versions. Clients preserve that order. |
| `harmony-artifacts` | — | The caller's artifacts, most recently updated first |
| `harmony-pages` | — | The caller's pages, ascending by `order` |
| `harmony-files` | — | The caller's files, newest first |
| `harmony-work-folders` | — | The caller's Work folders |
| `harmony-memories` | — | The caller's memories, newest first |
| `harmony-memory-pages` | — | The caller's memory pages |
| `harmony-memory-document` | — | The memory profile with its backfill state, or nothing |
| `harmony-memory-history` | — | The trail of edits to the profile and the pages, newest first |
| `harmony-model-logins` | — | The caller's logins by `order`: `login`, `provider`, `email`, `order`, `windows`, `limited`, `quotaUpdated`, `created` (no tokens) |
| `harmony-model-login-request` | `request` | A sign-in's `state`, `url`, `error` and `login` |
| `harmony-tunnel-devices` | — | The caller's computers: `device`, `name`, `platform`, `seen`, `created`, `machine` (no key hash) |
| `harmony-tunnel-calls` | `device` | The device's calls that are `queued`, `running` or `cancelled`, oldest first (Tunnel) |
| `harmony-tunnel-call` | `call` | One of the caller's calls in any state, or nil (a forwarded call's caller follows it) |
| `harmony-tunnel-jobs` | `conversation` | The conversation's script calls (not forwarded or `bash` calls), newest first, at most 50 (Background jobs) |
| `harmony-subagents` | `conversation` | The conversation's sub-agents, newest first (Sub-agents) |
| `harmony-librarian-ask-state` | `ask` | One of the caller's librarian asks, with its answer once there is one (Asking the librarian) |
| `harmony-tunnel-job` | `job` | The caller's newest script call (not forwarded or `bash`) whose id starts with `job`, or nil (Background jobs) |
| `harmony-account` | — | The caller's standing (Accounts): plan id and name, entitlements in effect, `grants`, `revokes`, `enforce`, `boost`, whether it is the owner, each window's limit (after `boost`), used spend, start and length (the app works out from the time whether it is still open and when it resets), and, for the owner only, `spend` and the plans it can choose (built-in and `plans`, by id and name) |
| `harmony-review-settings` | — | The caller's code review settings, or nothing before they are saved (REVIEW.md, Settings) |
| `harmony-version-control-systems` | — | The systems the caller can review: each enabled App whose current version adapts one, with the system's id and name (REVIEW.md, Adapters) |
| `harmony-code-reviews` | — | The caller's 50 newest code reviews, without their snapshots |
| `harmony-code-review` | `review` | One code review, whole |
| `harmony-hooks` | — | The caller's 50 newest `hook_requests`, newest first (HOOKS.md) |
| `harmony-recording` | — | The caller's context export state: `started`, `session` (Context export); nothing when never recorded |
| `harmony-feedback-reports` | — | The caller's feedback reports, newest first, each as `report` and its `resolution` from `feedback_resolutions`, nil while unresolved (Feedback reports; CLI.md, Data) |
| `harmony-rows` | `table`, `conditions` (`column`, `value` as text) | Up to 500 raw rows of one of the caller's tables (one with a text `owner` column), the caller's only, matching every condition (a value read as its column's type; text, number and bool columns only), without `model_logins`' `access`, `refresh`, `idToken`, `model_login_requests`' `verifier`, `oauthState`, `nonce`, `code`, `returnedState` or `tunnel_devices`' `keyHash` (CLI.md, Data) |

## Mutations

| Name | Does |
| --- | --- |
| `harmony-project-save` | Creates a project, or changes its title, description or archive time |
| `harmony-project-delete` | Deletes a project; its conversations, artifacts and pages stay, in no project |
| `harmony-conversation-save` | Creates a conversation, or renames, pins, archives, moves it to a project (or out of one) or changes its model |
| `harmony-conversation-delete` | Deletes a conversation and its messages |
| `harmony-conversation-read` | Clears `unread` |
| `harmony-conversation-dismiss-failure` | Clears `failure` and `unsent` |
| `harmony-send` | Adds the user's message (new, edited version, or retry target), lists its stored attachments in `files` (Moving bytes) and queues a `reply` command; clears the conversation's `failure` and `unsent`; creates the conversation when it is new |
| `harmony-stop` | Queues a `stop` command for a conversation's running reply |
| `harmony-conversation-retitle` | Queues a `title` command: the worker names the conversation again from its current branch (Titles) |
| `harmony-steer` | Adds a message event to a working conversation, interrupting a waiting script by default (Sub-agents) |
| `harmony-preferences-save` | Replaces the caller's preferences |
| `harmony-artifact-save` | Creates or replaces an artifact, including moving it to a project (or out of one) |
| `harmony-artifact-delete` | Deletes an artifact |
| `harmony-page-save` | Creates or replaces a page, including moving it to a project (or out of one) |
| `harmony-page-delete` | Deletes a page (its child pages are left as they are) |
| `harmony-work-folder-save` | Creates or replaces a Work folder |
| `harmony-work-folder-delete` | Deletes a Work folder |
| `harmony-memory-document-save` | Saves a person's edit of the profile: adds 1 to `version`, sets `manualEdited` and `updated` to `at`, keeps `backfill`, and adds a `profile` entry with the detail `Edited by hand` to `memory_history` |
| `harmony-memory-delete` | Deletes a memory |
| `harmony-memory-page-save` | Saves a person's edit of an existing memory page's `content`: sets `updated` to `at` and adds a `page` entry titled with the page and the detail `Edited by hand` to `memory_history` |
| `harmony-memory-page-delete` | Deletes a memory page and adds a `page` (or `work-page`) entry with the detail `Deleted by hand` to `memory_history`, at `at` (the page's `updated` from an app that does not send it) |
| `harmony-librarian-ask` | Queues a request for the librarian: a `queued` `librarian_asks` row with the caller's `ask` id; a repeated call answers the existing row (Asking the librarian) |
| `harmony-model-login-start` | Starts a sign-in: a `model_login_requests` row in `starting` (Model logins) |
| `harmony-model-login-key` | Links an NVIDIA NIM API key to the account (Model logins) |
| `harmony-model-login-finish` | Hands a sign-in's callback (`code`, `state`, `client`, or `error`) to the server |
| `harmony-model-login-delete` | Removes a login |
| `harmony-model-login-order` | Sets the rotation order to the given login ids |
| `harmony-tunnel-device-save` | Creates or replaces a computer: `device`, `name`, `platform`, `keyHash` (Tunnel) |
| `harmony-account-entitlement` | Owner only: `entitlement` (full name) and `setting` (`plan`, `on` or `off`); `on` puts it in `grants`, `off` in `revokes`, `plan` takes it out of both (Accounts) |
| `harmony-account-enforce` | Owner only: sets `enforce` |
| `harmony-account-plan` | Owner only: sets `tier` to `plan`, a built-in plan id or one in `plans` |
| `harmony-tunnel-device-delete` | Deletes a computer and its calls |
| `harmony-tunnel-seen` | Sets a computer's `seen` |
| `harmony-tunnel-relay` | Adds a forwarded call (`host_call`) for one of the caller's machines; answers the call id (Calls on another machine) |
| `harmony-feedback-resolve` | Marks one of the caller's feedback reports resolved with a `note`, replacing an earlier resolution; refuses an unknown report (Feedback reports) |
| `harmony-tunnel-script-run` | Adds a `run_script` call with no conversation (`call`, `device`, `folder`, `script`, `timeout?`, `at`) for one of the caller's online computers in one of its Work folders there; answers the call id (CLI.md, `harmony work run`) |
| `harmony-tunnel-call-claim` | Moves a `queued` call to `running`; answers nothing when it is not queued |
| `harmony-tunnel-call-finish` | Sets a `running` call's `output` and `loaded` and moves it to `done` |
| `harmony-tunnel-call-progress` | Sets a `running` call's `output` to its live output's last 16,000 characters (Background jobs) |
| `harmony-tunnel-job-stop` | Moves one of the caller's `queued` or `running` calls to `cancelled`; the computer stops it (Background jobs) |
| `harmony-device-log` | Saves a debug build's log lines (at most 500) to `device_logs` (Device logs) |
| `harmony-review-settings-save` | Replaces the caller's code review settings: one to five reviewers, a final review model, a Work folder of the caller's (REVIEW.md, Settings) |
| `harmony-review-request` | Records a `requested` code review of a change (`review`, `system`, `repository`, `change`, `at`), with the caller's settings; answers the review's id, or the running review of the same change (REVIEW.md, Requesting a review) |
| `harmony-hook-review` | Hook sessions only (HOOKS.md): records a review another service asked for, idempotent by `hook`, superseding the running review of an older revision of the same change; answers a `HookReceipt` |
| `harmony-recording-start` | Starts a context export session (`session`, `at`); answers the session's id. Refused without the `context_export` entitlement |
| `harmony-recording-stop` | Ends the account's context export session (`at`) |

## Worker

The server runs as several instances that form one KwiftDB replication group
(KiraDB spec section 9). Every instance runs a worker.

**Writes run on the leader.** Every mutation runs on the replication leader
(KiraDB spec section 9.6), and on a follower `SyncServer.change` throws, so the
worker never calls `change`. Each of its writes is a named, server-only
mutation (`access: .server`, which clients cannot call: the server answers
`noSuchFunction`) that the worker calls through `SyncServer.mutate`. A follower
forwards the call to the leader, and `mutate` returns once the instance has
applied the leader's entry, so the worker reads its own writes. `HarmonyWorker`
registers them (`ServerFunctions.make()` is `HarmonyFunctions.make()` plus
these), with typed `Codable` arguments:

| Mutation | Does |
| --- | --- |
| `harmony-reply-claim` | Claims a `reply` command if it is still `queued` (`running`, `instance`, `lease`), creates the streaming assistant message and its two streams, marks the conversation `running`; answers the reply's start, or nothing when another worker won |
| `harmony-reply-append` | Appends one chunk to the reply's text or thinking stream |
| `harmony-reply-parts` | Replaces the streaming reply's `parts`, and its `blocks` when given (Message blocks) |
| `harmony-reply-renew` | Renews the command's `lease` |
| `harmony-reply-finish` | Ends the reply: final text, thinking and usage into the row, the blocks completed with what streamed after they were last written, state `sent`/`cancelled`, or on failure the reply and the message it answered removed, streams completed or failed, command and conversation settled, the conversation's `failure` and `unsent` set or cleared |
| `harmony-reply-recover` | Requeues running commands whose lease expired, and fails their streaming replies |
| `harmony-stop-complete` | Completes a queued `stop` command, or a `title` command the worker takes |
| `harmony-session-save` | Saves an agent transcript |
| `harmony-schema-install` | Creates Harmony's tables, or checks they match (server setup) |
| `harmony-catalog-publish` | Makes `providers` hold exactly the server's model catalog (server setup) |
| `harmony-memory-remember` | Adds a `memories` row unless the person keeps the same text, ignoring case; answers whether it was added (a repeated call finds its own row) |
| `harmony-memory-document-write` | Writes the librarian's profile while `memory_documents.version` is still `base`: version + 1, its `voice` stamped, `updated`, `manualEdited` and `backfill` kept, a `profile` history entry; answers whether it wrote |
| `harmony-memory-page-write` | Creates or replaces a memory page (an existing page keeps `created`) and adds a `page` history entry; a page already as given is left alone |
| `harmony-prompt-cache-pin` | Saves a `prompt_caches` row |
| `harmony-librarian-ask-claim` | Takes a `queued` librarian ask for an instance (`answering`); answers whether this call took it |
| `harmony-librarian-ask-finish` | Ends a librarian ask: `answered` with its answer, or `failed` with the reason |
| `harmony-librarian-asks-prune` | Deletes librarian asks last changed before a time |
| `harmony-device-logs-printed` | Deletes the `device_logs` lines the server has written to its log |
| `harmony-model-login-save` | Creates or replaces a `model_logins` row (sign-in, refresh) |
| `harmony-model-login-usage` | Sets a login's `windows`, `quotaUpdated` and `limited` |
| `harmony-model-login-request-update` | Advances a sign-in request |
| `harmony-conversation-login` | Records the login a provider served a conversation with |
| `harmony-conversation-title` | Sets a conversation's generated title while its title is still the one the reply began with |
| `harmony-tunnel-call-start` | Adds a `queued` `tunnel_calls` row (Tunnel) |
| `harmony-tunnel-call-cancel` | Moves a call that is not `done` to `cancelled` |
| `harmony-tunnel-calls-prune` | Deletes calls that ended more than 24 hours ago |
| `harmony-account-owner` | Sets `serverOwner` on `owner`'s row (made on `max20x` when missing) and clears it on every other row (Accounts) |
| `harmony-conversation-loaded-tools` | Adds HSR tool names to a conversation's `loadedTools`, keeping order and skipping ones already there (Tool discovery) |
| `harmony-conversation-context` | Sets a conversation's `contextTokens`, model `contextLimit` and `compactionTarget` (Context) |
| `harmony-agent-report` | Delivers a sub-agent's ended reply as a conversation event (Sub-agents) |
| `harmony-steering-take` | Answers and clears a working conversation's waiting events and legacy steering (Sub-agents) |
| `harmony-review-call-start` | Sends a code review's adapter call (`vcs.snapshot` or `vcs.publish`) to the Work folder's computer as a `host_call` in that folder, unless one is out (Code reviews) |
| `harmony-review-call-failed` | Ends a code review's failed adapter call: retried later, or the review `failed` after five attempts |
| `harmony-review-wait` | Sets or clears why a code review waits (`waiting`) |
| `harmony-review-snapshot` | Stores a `requested` review's snapshot and starts its reviewer sessions: `reviewing` |
| `harmony-review-judge` | Stores a `reviewing` review's reviewer reports and starts its final review session: `judging` |
| `harmony-review-judge-again` | Sends a `judging` review's final review session the reason its answer could not be read, once |
| `harmony-review-decide` | Stores a `judging` review's decision: `publishing` |
| `harmony-review-published` | Stores a `publishing` review's publication: `published` |
| `harmony-review-fail` | Ends a review that is not `published` as `failed`, with why |
| `harmony-work-switch` | Switches a chat to Work for its reply's `switch_to_work` call: sets `kind` `work` and `upgrade` with the reply as `after` and the model's `reason`, keeping its `folder` and `device` (Where a conversation works) |
**Server setup.** A replicated database is written only through its log, so
an instance never creates tables or publishes the catalog directly. At start,
before its worker runs, every instance calls `harmony-schema-install` and then
`harmony-catalog-publish` through the leader, retrying while no leader is
known. Both are idempotent, so the second instance's calls change nothing.

**Group settings.** `HARMONY_GROUP` lists every member as `id=host:port`
(the same on every instance; `HARMONY_INSTANCE` names this one and its port
is where it listens for the others), `HARMONY_REPLICATION_SECRET` is the
shared secret (32+ characters) and `HARMONY_REPLICATION_TRUST` the PEM roots
the other members' certificates chain to. Without `HARMONY_GROUP` the server
runs alone, and the worker's live members are just itself.

The mutations take their times as arguments, like every mutation. `mutate` is
not deduplicated, so a call whose outcome was lost may run twice, and every
step is safe to run twice: `append` ignores a sequence the stream already
holds and a stream that has ended; `finish` does nothing on a reply that is
already `sent`, `failed` or `cancelled` (so a late call cannot undo recovery);
`parts` and `renew` only touch a reply or command that is still running;
`recover` finds nothing the second time. Only `claim` decides who owns a
command, and the leader runs it one call at a time, so exactly one worker wins
each command.

**Reads are local.** A worker reads the queue, the conversation and the
transcripts from its own instance's database (a read-only run, which works on a
follower). A follower's copy may trail the leader's, so a read only suggests
what to do: every write that depends on it re-checks the rows on the leader.

A worker waits on `SyncServer.commits`, and on a short timer, and looks at
queued commands in `created` order through the `commands` queue index. It
claims one with `harmony-reply-claim`, which succeeds only while the command is
still `queued`, setting it `running` and recording its instance id in
`instance`. Among the members the leader reports `live`, a worker first tries
the commands whose id hashes to its own place in that list, then any command
left queued for longer than one election timeout, so work spreads across
instances and a command never waits on an instance that is gone.

A running worker renews `lease` on its commands at least three times per
expiry (every 1.5 seconds against an expiry of 4.5), so a live reply's lease
never runs out however long it streams. A command whose lease is older than
three election timeouts belongs to an instance that died: any worker sets it back to `queued` and fails its streaming message with
the partial text kept. The failed message stays as an earlier version of the
reply: the conversation's `activeLeaf` goes back to the message it answers, so
while the command waits, every device shows that message waiting for its
reply, never a failed reply under a running composer. At startup a worker does the same for every command
marked as its own instance's, and waits for a leader when the group has none
yet.

The worker runs the agent harness through the AI Gateway and writes the reply
as above. `stop` cancels the conversation's running reply on whichever
instance runs it, since that instance sees the `stop` command commit. A stop
cancels only the model stream. The reply then settles at once, outside that
cancellation: the gathered text is written and the reply ends `cancelled`, so
a stop never waits on the lease or a recovery. A stop that finds the
conversation `queued`, its reply not started by any instance, ends that
reply's command and makes the conversation `idle` at once, so a reply stopped
before it starts never keeps a running composer.

**What a reply asks the model for.** A reply runs on the command's model
route, else its conversation's, else the server's default, with the command's
thinking level, else the conversation's, as the request's reasoning effort
(`auto` or none leaves the model's default). Every request carries a prompt
cache key per person and model (`harmony:<owner>:<provider>/<model>`), so
replies that share the instructions and memory at the front of the prompt
reach the same provider cache.

**Web tools.** With `PARALLEL_API_KEY` set, every reply gets `web_search`
(Parallel's `/v1/search`: an objective, three keyword queries, `basic` or
`advanced`, up to 25,000 characters of sources) and `web_fetch` (Parallel's
`/v1/extract`: up to ten URLs, the parts relevant to an objective or whole
pages, up to 40,000 characters). Both answer the model with numbered sources
(title, URL, date, text); a failed request answers with why, and the reply
goes on. Without the key, replies have no web tools.

**Code reviews.** `ReviewCoordinator` (REVIEW.md, The pipeline) looks at
`code_reviews` that are not `published` or `failed` every 5 seconds, on
every instance, like the scheduler's dispatcher: its reads only suggest what
to do and every write is one of the `harmony-review-*` worker mutations,
which re-check the review's state on the leader, so a step happens once
however many instances try it. Session ids, command ids and message ids are
made by the coordinator and passed in, so a repeated call finds its own
rows. An adapter call is a `tunnel_calls` row (`host_call`, the App's plugin,
`vcs.snapshot` or `vcs.publish`, the review's Work folder and its device,
timeout 300 seconds) that the coordinator follows to its end; its answer is
the HSR answer's payload. Sessions are started with the same records
`harmony-send` writes (a `work` conversation with `review` set, the first
message, a queued `reply` command), so the reply worker runs them like any
Work reply.

## Database migrations

A change to data already stored (re-encoding keys, moving rows, reshaping
values) is a numbered migration that the server applies once, before it
serves anything. `HarmonyMigrations.all` (`Core/Sources/HarmonyCore/Data/Migrations`)
lists them by id; KwiftDB's `DatabaseMigrator` runs them. New tables are
not migrations: `harmony-schema-install` creates them. A change to an existing
table's schema, optional columns added included, is a migration
(`TableColumnsMigration` remakes the named tables with their current schema
and carries every row across unchanged).

**Ids.** Every migration has a permanent positive id and a kebab-case name.
A new migration takes an id above every existing one and is appended to the
list. A migration is never renumbered, reordered or removed: one that turns
out wrong is corrected by a new migration.

**Ledger.** The database records each applied migration under the catalog
key `("c", "migration", <id>)`, the id written as twelve zero-padded digits
of text. The value is a document: `id`, `name`, `applied` (milliseconds since
1970) and `summary` (the migration's own one-line account of what it did).
The ledger is server-local: it is not a table and does not sync.

**At start.** A lone `harmonyd` opens its database through the migrator,
before sync, the worker or HTTP start:

1. A restore or migration run that a crash interrupted is finished or
   undone first (see Failure).
2. The ledger is compared with the list. A ledger id the list does not have
   means a newer build migrated the database, and the server refuses to
   start. A pending id below the highest applied one would run out of order,
   and the server refuses to start.
3. With nothing pending the database opens as it is. Otherwise every stored
   block is read and checked, so damage is found before anything changes.
4. A checkpoint of the database goes to `migration-checkpoints/<time>-before-<id>`
   inside the data directory, and the run marker `migration-checkpoints/RUN-IN-PROGRESS`
   names it.
5. Each pending migration runs in id order, then checks its own
   postcondition, then is recorded in the ledger.
6. Every block is read and checked again, the marker is removed, and only
   the newest three checkpoints (and displaced databases) are kept.

A checkpoint is a whole KwiftDB directory: sorted tables are hard-linked
(they never change once written), logs are copied, and `MANIFEST` is written
last. It costs almost no space until compaction retires the tables it links.

**Failure.** A migration that throws, a failed postcondition and a failed
block check all roll the run back: the database closes, its store files move
to `migration-checkpoints/<time>-displaced`, the checkpoint's files are put
back, and the server logs the error and refuses to start. A migration never
guesses: data it cannot decide about (for the keyspace migration, a key
neither encoding places, or a rewrite whose target already holds different
bytes) fails it, and the error lists the keys. A crash at any point leaves
the run marker, and the next start restores the checkpoint before anything
else. A restore writes `RESTORE-IN-PROGRESS` into the data directory before
it moves a file and removes it when done; KwiftDB refuses to open a
directory holding it, and the next start finishes the restore.

**Replication groups.** A group member writes its database only through the
log, and migrations write the raw database, so members do not migrate: a
member logs the migrations and starts.

**`harmony-migrations`** (the `Server` package) works on a stopped server's
data directory: `status` prints the ledger and what is pending, `rehearse`
runs every pending migration on a checkpoint copy and throws the copy away,
`apply` does what the server does at start, `checkpoint <data directory>
<destination>` hard-links a copy of a stopped server's database (seconds;
refused while a run or restore is unfinished), `survey <directory>` runs
migration 1's rewrite on such a copy without writing anything and reports
what it would move and every key it would refuse (exit status 3 when it
would), so a production run's refusals are found while the server serves,
and `abandon` ends an
interrupted run without restoring its checkpoint (the run marker goes, the
checkpoint is kept until pruned). `abandon` is for a run known to have
changed nothing, such as one stopped while migration 1 was still surveying,
after which the server kept writing: restoring would lose those writes.
Anything else is a usage
error that touches nothing; KwiftDB's directory lock refuses every command
while `harmonyd` has the database open.

| Id | Name | What it does |
| --- | --- | --- |
| 1 | `keyspace-number-encoding` | Moves every key in `t`, `i`, `c`, `s` and `r` that KwiftDB wrote with the legacy numeric encoding (each number's exponent one lower than the specification, as KwiftDB wrote them before 2026-11-26) to its specification position. Where both readings of a row key's table id name real tables, the table whose schema the row's fields fit decides; an index key's id is read among the catalog's index ids. It is one KwiftDB bulk rewrite (`Database.rewrite`): the store is read once and written once as new tables, which replace the old in one manifest write, so its memory follows the tables being merged, not the database. A move landing on a key that holds different bytes, or on a key that is itself moving, is a conflict; conflicts and keys it cannot place stop it before anything is installed. Progress is logged every few seconds. Stream chunks (`d`) are left alone. |
| 2 | `preferences-model-names` | Renames `preferences.titleFallbackModel` to `fallbackModel` and `memoryModel` to `backgroundModel`: the table is remade with the current schema and every row is carried across with only those two fields renamed. |
| 5 | `work-memory` | Gives `memory_documents` its optional `work` and `workVersion` columns and `memory_pages` its optional `work` (Work memory): each table is remade with the current schema and every row is carried across unchanged. |
| 4 | `memory-change-origins` | Gives `memory_history` its optional `page` and `conversation` columns and `prompt_caches` its optional `memoryEntries` (Memory in prompts): each table is remade with the current schema and every row is carried across unchanged. |
| 6 | `conversation-work-places` | Gives `conversations` its optional `device` and `upgrade` columns (Where a conversation works): the table is remade with the current schema and every row is carried across, changed only so: a row with a `folder` gets the `device` of the owner's first Work folder (key order) with that `path` and a device, the computer its tunnel tools already ran on, else stays on Cloud; a `chat` with no `folder` gets the `folder` and `device` of the owner's most recently updated Work conversation with a folder, else stays on Cloud with no folder. |
| 7 | `code-review-sessions` | Gives `conversations` its optional `review` column (REVIEW.md, Review sessions): the table is remade with the current schema and every row is carried across unchanged. |
| 8 | `remove-alight-app` | Removes the `alight` App, which became Paper, native in the app (PAPER.md), from every account: its `apps`, `app_versions` and `app_catalog` rows, its `plugin_hooks`, the `timers` it created and its `scheduled_runs`, as `harmony-app-remove` would. Pages are untouched; a `changedBy` of `alight` keeps naming who last changed a page. |
| 9 | `preferences-avatar` | Gives `preferences` its optional `avatar` column (Library and settings): the table is remade with the current schema and every row is carried across unchanged. |
| 10 | `project-pins` | Gives `projects` its optional `pinned` column (Projects): the table is remade with the current schema and every row is carried across unchanged. |
| 11 | `harmony-publisher` | Adds the `harmony` publisher, named Harmony (Publishers), and has every `app_catalog` and `app_versions` row whose details name "Sunday" name `harmony`, in place. |
| 12 | `unlisted-subagents` | Takes every sub-agent (a conversation with a `parent`) out of `conversation_index` and `project_conversation_index`, in place: sub-agents show only in their parent's Tasks (Sub-agents). |
| 13 | `app-function-groups` | In place, every `app_catalog` and `app_versions` row of an App with groups keeps only its ungrouped functions, with `functionCount` and each group's count; every function of that version moves to `app_functions` (App functions). |
| 14 | `conversation-events` | Adds the optional `events` column to conversations (Conversation events). |
| 15 | `tunnel-host-tools` | Adds optional host-tool reports to tunnel devices (Required host tools). |
| 16 | `monitor-progress-sequence` | Adds the optional last committed monitor batch sequence to tunnel calls (Monitor scripts). |
| 17 | `feedback-screenshots` | Adds the optional list of additional screenshots to feedback reports (Feedback reports). |
| 18 | `workspace-sync-preference` | Adds the optional automatic Work folder sync preference (Automatic Work folder sync). |

## Tool calls as the person sees them

Every tool's schema ends with a `description` string (required in replies,
described by prompt section `tool-call.description`), unless the tool has its
own argument of that name: a few words on what the call does. It is an
ordinary argument the tool receives and may ignore; the call keeps it as its
`purpose`, which the app shows first. A tool whose own argument already says
it (`purposeField`: `web_search`'s `objective`) gets no `description`; that
argument is the purpose and stays in `fields`, so the app shows no separate
description. A tool's `hiddenFields` (`web_search`'s `mode`) are left out of
`fields`. A call's `MessagePart`
keeps `purpose`, `fields` (each argument as text, in the schema's order) and
`input` and `output` as readable text (`ToolCallText`): text as itself, lists
one item a line, objects as `name: value` lines.

## Temporary chats

A conversation started temporary (`NewConversation.temporary`) has no
`conversation_index` or `project_conversation_index` entry, so it is never in
history on any device; only the device that started it lists it, in memory,
until a new chat or the app quits. Projects have no temporary conversations.
Its replies never change memory: no memory-writing tools, no mining, and no
prompt-cache pin. `personalized` replies still get the memory profile and the
reading tools; `unpersonalized` replies get no memory at all.
`harmony-conversation-save` with `keep` clears `temporary`: the conversation
joins history and its next replies are ordinary ones.

## Migration from V1

V1 is the C++ core. On the AWS box its data is in `/home/ubuntu/.harmony`: the
owner's store in `store/` and one store per other account in `users/<Clerk user id>/`,
all with the same layout. `harmony-migrate` (the `Tools` package, library
`HarmonyMigration`) reads those stores and writes a V2 KwiftDB data directory
and a file store. It lives in `Tools`, beside `harmony-server`, because it is
an operator's tool, it needs only `HarmonyCore` and KwiftDB, and `Server`
requires macOS 27 and pulls in QUIC and Hummingbird, which the box does not
need. It runs on the box, so it builds as a static Linux executable.

### Reading V1

The importer opens every source file read-only and never creates, locks,
truncates or renames anything under the source (V1's own opener truncates a
torn tail; the importer's reader does not). It reads `projects.kten`,
`conversations.kten`, `conversations/<id>.kten`, `memory.kten`, `settings.kten`
and the blobs in `files/`. It does not read `trash/` (deleted conversations
stay in the backup only) or `icons/`.

A `.kten` file is an append-only log of lines `<crc32 as 8 lowercase hex digits> <value text>`.
The importer follows V1's reader: empty lines are ignored; a line with a bad
prefix, a checksum that does not match, or value text that does not parse is
damaged and skipped; bytes after the last newline are a torn tail and are
ignored; for each id the last record wins; a `...Deleted` record removes the
id; a `Setting` record without `value` removes its key; a `Memory` with
`status: .Rejected` removes the memory. Value text is a Kira value literal
(`kten_from_text` in `Core/src/kten_text.cpp`); the importer has its own reader
for it. Text that is not valid UTF-8 is read with replacement characters and
reported as a warning.

The importer streams: it reads a log a line at a time and one conversation at a
time, copies blobs in 256 KiB chunks, and keeps only the settings of a store
and the messages of the conversation in hand in memory.

### What each V1 record becomes

Ids are kept. Times are V1's milliseconds. The root store's owner is the
Clerk user id given with `--owner` (`HARMONY_OWNER` in `/home/ubuntu/.harmony/server.env`);
`users/<id>` belongs to `<id>`. A `users/<owner>` store is an early leftover
(the owner's data has always been in `store/`): it is skipped, reported, and
stays in the backup only, so it cannot overwrite the owner's account and
preferences.

| V1 | V2 |
| --- | --- |
| `Project` | `projects`: `name` is `title`; `instructions` is `description` (nil when empty); `archived` is `updated` when true, else nil. Two V1 projects are not projects: the one named by the `work.project` setting (Work) and the first one named `Local` (the personal space). Nothing names them: their conversations and pages are in no project |
| `Page` | `pages`: `project` is the V1 project (nil for Work and Local); empty `parent`, `icon` and `section` are nil; `blocks` stays the JSON text |
| `Conversation` | `conversations`: `project` is the V1 project (nil for Work and Local); `pinned_at`, `archived_at` and `last_reply_at` of 0 are nil; `unread` is `last_reply_at > read_at`; `runState` is `idle`; `leaf` is `activeLeaf`; `provider` and `model` are `modelRoute` (nil when there is no model); `reasoning` is `thinking` (nil when empty); `kind` is `work` in the Work project, else `chat`; `folder` is the `path` of the `work.folder.<conversation>` setting |
| `Message` | `messages`, below |
| `Memory`, `MemoryPage` | `memories`, `memory_pages` (an empty `durability` is nil) |
| attachment blob and `file.<id>` | `files` and the file store, below |

**Messages.** A V1 thread is a tree with `Tool` messages between an assistant
message and the next one. Each `Tool` message is folded into the assistant
message that made the calls, and a message that followed it becomes a child of
that assistant message (a leaf that was a `Tool` message moves the same way).
Then:

- `role` is `user`, `assistant` or `system`. `text` is the content, or for an assistant message its `Text` outputs joined with a blank line; `thinking` is its `Reason` outputs joined the same way, nil when there are none. An assistant message with no outputs and a `content` keeps that content as its text.
- `blocks` has one block per output in order: `Text` is `text` with its `phase`; `Reason` is `reasoning` with `signature`, `origin` and `fullReasoning`; `Call` is `call`.
- `parts` has one part per `Call`: `tool`, `input` (the JSON text V1 stored), and the matching result: `output`, and `error` when the result failed, with state `completed` or `failed`. A call with no result is `failed` with no output. A result that matches no call is dropped and reported.
- `status` `Complete` is `sent`, `Stopped` is `cancelled`, `Failed` is `failed`. A message V1 left in `Streaming` (the reply never finished) is `failed`, keeps its partial text, and its `failure` says it was still streaming when migrated.
- `model` is the V1 model with the conversation's `provider`, for assistant messages that have one. `usage` is nil (V1 did not keep it per message). `updated` is `created`.
- A parent that is not in the thread makes the message a root (warning).
- Attachments: `kind` is `image` for an `image/*` type, else `file`; `location` is the file store key when `files/<id>` exists, else nil (warning).

**Files.** Every `file.<id>` setting becomes a `files` row (empty
`conversation`, `message` and `source` are nil), whether or not a
message carries the file, so Library texts are kept. An attachment on a message
with no `file.<id>` setting gets a row made from the message (`created` is the
message's, `conversation` the conversation's). The blob
`files/<id>` is copied to the file store under `files/<owner>/<id>`. A file
whose blob is missing keeps its row with no `location` (warning). A blob that no
setting or message refers to, and unfinished `*.partial` uploads, are not
copied and are reported.

**Settings.** Everything V1 keeps in `settings.kten` that has a home:

| V1 key | V2 |
| --- | --- |
| `preferences{content,updated}` | `preferences.profile`, `updated` |
| `route.chat.home` | `preferences.homeModel` |
| `reasoning.chat.home{level}` | `preferences.homeThinking` |
| `favorites`, `favorite.<provider>:<model>{thinkingVariant,subtitle}` | `preferences.favorites` (a key is split at its first `:`) |
| `route.title.<Local>`, `route.fallback.<Local>`, `route.memory.<Local>` (the personal space's) | `preferences.titleModel`, `fallbackModel`, `backgroundModel` (a route with no model is not written) |
| `work.project{id}` | which V1 project is Work |
| `work.folders` | `work_folders` (an entry with no id is skipped and reported) |
| `work.folder.<conversation>{path}` | `conversations.folder` |
| `context.<conversation>{prompt,output,provider,model,at}` | `conversation_contexts` |
| `memory.document{document,version,manual_edited_at,updated_at}`, `memory.backfill{status,processed,added,error,updated}` | `memory_documents` (a time of 0 is nil) |
| `memory.history` (list of `{at,kind,title,detail}`) | `memory_history`, numbered from 0 in V1's order |
| `file.<id>` | `files` |
| root store only: `account.<user>`, `usage.<user>`, `spend.<user>` | `accounts` (owner `<user>`). V1's loading rules are applied: the tiers `tier1`, `tier2`, `tier3` become `pro`, `max5x`, `max10x`; entitlement names get the `com.harmony.ai.` prefix and V1's renames (`web` is `web_search`, `files` is `file_attachments`, and so on); `boost` is 100 when absent; `blocked` and `enforce` are true when the integer is not 0. A missing `spend` stays nil |
| root store only: `tier.<id>` with a `name` | `plans` (one without a name resets the plan to the built-in one and is not written) |
| root store only: `default_model`, `default_model.<scope>` | `default_models` (`default` for the first) |

`preferences` gets a row only when one of `preferences`, `route.chat.home`,
`reasoning.chat.home`, `favorites` or one of the personal space's title,
fallback or memory routes exists. Every other setting is not migrated, and each
key is listed in the report as skipped. That covers the other projects' routes
(`route.chat.<project>` and the title, fallback and memory routes: V2 keeps
those per account), project state documents (`state.<project>`: V2 has no
project memory), what V1 keeps for features V2 does not have yet (artifacts,
subscriptions and App Store tokens, exports, model promos and classes, tunnel
devices, the Work target, the ChatGPT import state) and stale keys of deleted
projects and conversations. They stay in the backup.

### Idempotency

Every row is keyed by its V1 ids, so a re-run replaces the rows a former run
wrote with the same values and adds what V1 gained since. A blob already stored
under its key with the same size is not copied again; one with another size is
replaced. Nothing is ever deleted from the V2 side, so a record V1 removed
since stays until the V2 directory is made again. Messages written by the V2
server after the migration are not touched by a re-run unless V1 holds a message
with the same key.

### Report and verification

A run prints the counts (stores, rows per table, blobs and bytes, and every
`skipped.*` and `warnings.*` count) and writes every issue to `--report`:

- **skipped**: damaged lines and torn tails (with file and line), orphan thread files, orphan and partial blobs, tool messages and results that match nothing, unmigrated settings.
- **warning**: invalid UTF-8 replaced, dangling parents, a leaf that is not a message, attachments or files whose bytes are missing, conversations whose project does not exist, favorites that have no `provider:model` form.
- **mismatch** (verification only).

`--verify` writes nothing. It walks the source again exactly as an import does
and, for every record, looks the row up in the V2 database and compares it in
full; for every blob it checks the stored size and compares the bytes of a
sample (`--deep-every N` compares one blob in N by a stable hash of its key; 1
compares all). It then compares the number of rows of each V2 table with the
source's count (messages conversation by conversation). It exits non-zero when
anything is missing or differs.

### Running it on the box

`Tools/scripts/migrate-v1.sh` runs on the box and does, in order:

1. **Preflight.** The tools it needs exist; the importer runs; the source has `store/`; the owner is known (`--owner`, else `HARMONY_OWNER` from `server.env`); the output directory is new (or `--rerun`); free disk space on the backup and output filesystems covers a gzip of the source plus a copy of it plus 20% (the box has about 31 GB free; the source is about 3 GB); free memory is shown (the box has 3 GB RAM, nearly all used: the importer streams).
2. **Backup.** `tar | gzip` of `.harmony` to `<backup dir>/harmony-<UTC date>.tar.gz`, its SHA-256 in `harmony-<UTC date>.tar.gz.sha256`, checked with `sha256sum -c` and `gzip -t`. V1 may still be running: files that change while being read are noted, and a re-run later picks up what changed.
3. **Import** into `<out>/data` and `<out>/files`, with the report in `<out>/import-report.txt`.
4. **Verify**, report in `<out>/verify-report.txt`.
5. **Summary**: backup path and checksum, output paths, the counts and issue totals.

It does not stop or start any service, and never writes under the source: the
backup and the output are new files elsewhere. It does not switch the server to
the new directories; that is done afterwards by setting `HARMONY_DATA_DIRECTORY`
and `HARMONY_FILES_DIRECTORY` (with `harmony-server env`) and restarting.

Build the importer for the box on a Mac with the static Linux SDK:
`cd Tools && swift build --swift-sdk aarch64-swift-linux-musl -c release --product harmony-migrate`,
copy `.build/aarch64-swift-linux-musl/release/harmony-migrate` and the script to
the box (`ssh "$(cat ~/.harmony/box)"` reaches it over NetBird; the files can
be sent through its stdin, for example
`ssh "$(cat ~/.harmony/box)" 'cat > /tmp/harmony-migrate' < harmony-migrate`),
then on the box:

```sh
chmod +x /root/harmony-migrate /root/migrate-v1.sh
/root/migrate-v1.sh --importer /root/harmony-migrate --out /home/ubuntu/harmony-v2
```

Options: `--source DIR` (default `/home/ubuntu/.harmony`), `--owner ID`,
`--backup-dir DIR` (default `/home/ubuntu/harmony-backups`), `--chown USER:GROUP`
(owner of the output), `--rerun` (use an output directory that exists: import
again over it), `--verify-only` (skip the backup and the import).


### Conversation navigation sync

Conversation list navigation uses `conversation_index` ordered by `(owner, position)`,
not a scan of the `conversations` table. The server reads 51 index keys for a
50-row cursor page. KwiftDB's bounded prefix scan records only that portion
of the ordered range as a subscription dependency: the remaining history does
not replicate to the device. The storage engine currently reads the full
range internally on the **server** before truncating, so paging bounds client
replication but not server-side scan I/O. On first installation of the index,
existing server conversations are backfilled once. Conversation mutations keep
the index current; changing `updated` removes the obsolete position and writes
the new one in the same transaction.

The sidebar and Chats page request older cursor pages when scrolled. Displayed
chat titles and opened chats are added to the device's persistent tracked set;
tracked conversations keep their dedicated metadata subscription. The 25
most recent conversations (newest first by `updated`, as the list orders them)
keep their messages subscribed while the app runs, so opening one shows it at
once and already synced; a conversation that leaves the 25 is let go, and one
that joins them is subscribed. Any other conversation's messages are
subscribed only while its screen is open. Subscribing every tracked chat's
messages made each reconnect re-send and re-run dozens of message queries on
the device, which is why the always-subscribed set is bounded. The replica
keeps rows the server releases, so a chat opened before shows its cached
messages at once and offline, then syncs, and it keeps the 12 queries let go
last subscribed (`Replica.keepLingering`), so going back to a chat opened
lately shows it at once, already synced, with no loading page.

A reconnect re-subscribes every live query, and the server restates each
held range. The replica writes and reports only rows that differ from what it
stores, so a query whose rows did not move does not run again on the device.
Sessions stay up while quiet: the client sends a `heartbeat` sync message
every 4 seconds (the QUIC idle timeout is 10), which the server answers with
nothing; the transport's own keepalive stops after traffic arrives between its
pings, and dropped sessions made every query re-subscribe every ~13 seconds.

The app opens on the account signed in last, before Clerk has loaded, and
opening the replica reads no rows, so launch shows the shell at once whatever
the replica holds. A replica found corrupt when it opens, or later by a read or
write, is deleted and opened again; it fills as it syncs.

A write to the store, on the server or a replica, only appends to the log and
updates the memory table; a full memory table is frozen, still readable, and
written out and compacted by `maintain()`, which the server runs as a service
and a connection runs beside its session. Compactions merge only overlapping
tables and cut their output at 2 MB, so no read or write waits on upkeep
(slowest write under 100 ms with 40 MB going through the store).
**Search.** The app matches chat titles and file names it holds, and asks
the server for messages through `harmony-search` (`MessageSearchQuery`:
`text`). Text is split into terms (`SearchTerms`): runs of letters and
digits, lowercase without accents, at least two characters, cut at 32. Every
term must appear in a message; the last may be the start of a term when it
has three characters or more and the text does not end in a space or a
quote; double-quoted text must appear as written, words in that order. The
answer (`MessageSearchResults`) is up to 30 hits, newest first, each with
its conversation's title, kind and project and about 120 characters of the
message around the first match; temporary conversations are left out. Only
a message's `text` is searched, for user and assistant messages; thinking
and tool output are not.

Messages are found through `search_terms` (`owner`, `term`, `position`,
`conversation`, `message`; key `owner`, `term`, `position`), one row per
distinct term of each message, `position` being the reverse creation time
then the message id, so each term's rows are newest first. `HarmonyRows`
writes and removes a message's terms in the same run as the message, on
every save and removal. A search reads the newest 400 rows of each term (or
of the terms the last word starts), keeps the messages every term has, then
reads only those messages and their conversations, so its cost and what it
syncs to the device do not grow with the archive. Messages from before the
index are indexed by the server's search backfill: `harmony-search-backfill`
(server only, `SearchBackfillStep`: `owner`) indexes an account's next 20
conversations in id order and records how far it got in `search_backfill`
(`owner`, `after`, `done`; server only, no query reads it); the server runs
it at start for every account not done, 200 ms apart.

Project pages can request further
older titles explicitly; project item queries use a separate ordered project index with bounded
50-item reads, rather than scanning all conversations in the project.
