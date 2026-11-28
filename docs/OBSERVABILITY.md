# Harmony observability

Status: specified on 2026-11-26; to be implemented.

`harmonyd` is the database of record, the sync host, the reply worker and the
custodian of every account's model traffic. Its log is how the operator knows
whether the server booted, migrated, accepted a session, applied a mutation,
ran work or failed. This document is the law for what it logs. It is precise
in the other direction too: a log that cannot be trusted because telemetry
floods it is not observability.

`docs/DATA.md` remains the law for data and behavior. This document does not
change what the server does; it makes what the server does visible. Where the
two seem to conflict, the question is for the owner, not an implementation
freedom.

The implementation uses KiraLog: typed structured events, lazy capture and
per-subsystem runtime levels. No event in this specification depends on a
particular macro spelling; the semantics here are the contract the macros and
their call sites must deliver.

## Rules

- **Typed events.** Every line is one typed event with a stable event id, a
  subsystem, a level and typed fields. No free-form log call is an operational
  event. Adding or changing an operational event means changing this document
  first. Level checks, repeat suppression and budgets run before lazy field
  capture: a suppressed event costs its type and key, not formatting or
  evaluating its payload.
- **One operation, one story.** Lifecycle boundaries are explicit: accepted or
  refused, started and finished, applied or failed. Success is not silent when
  it is itself operational (a boot, a migration, a session, a reply, a model
  request). High-frequency internals stay below the default level.
- **No trash.** Repeated failures are deduplicated and summarized. Per-packet,
  per-chunk, per-heartbeat and per-keystroke diagnostics never appear at the
  default level. The exact machinery is in Anti-trash.
- **Everything that takes time says so.** The duration field is always
  `took_ms`; phase durations end in `_ms`. Timings has the exact rule.
- **Errors stay typed.** An error event carries the error's stable kind and
  runtime type as well as its exact text. A string alone is not enough, and a
  type alone is not enough.
- **No secrets and no user content.** Credentials, tokens, keys, cookies,
  authorization headers, prompts, message text, memory text, file contents,
  command text and mutation arguments never enter the journal. Ids, counts,
  statuses, types and durations are enough.
- **Correlation, not narration.** Events carry ids (`owner`, `device`,
  `conversation`, `reply`, `mutation`, `call`) so the operator can follow the
  operation. They do not carry prose retellings of the data.

## Event schema

Every event has these envelope fields:

| Field | Meaning |
| --- | --- |
| `at` | UTC emission time, RFC 3339 with milliseconds |
| `level` | `trace`, `debug`, `info`, `notice`, `warning`, `error` or `critical` |
| `subsystem` | One subsystem from the taxonomy below |
| `event` | The stable dot-separated event id from the inventory |
| `message` | A short fixed human sentence for journal readers |

The journal projection is one line per event:

```text
<at> <LEVEL> <subsystem> <event> <message> <key=value>...
```

Fields render as `key=value`. Strings that contain whitespace, quotes or
control characters render as JSON strings; newline-bearing errors are escaped
onto the one line. Field order is stable: the event type decides it. Structured
storage may keep richer typed values, but the journal projection must keep at
least the fields this document names.

### Names and correlation fields

- Field names are lowercase snake_case. Boolean names read as facts
  (`replaced`, `written`). Counts are plural nouns (`rows`, `writes`,
  `models`). Byte counts end in `_bytes`; millisecond durations end in `_ms`.
- `owner` is the account identity, exactly as rows and functions call it. The
  spelling `account` is not used in new events.
- `device` is a tunnel device's id. `machine` is its six-character Work
  machine id. They are never interchanged.
- `client` is the durable sync client id. `connection` is the ephemeral
  in-process connection id. `session` is a model-export or agent session only;
  it never means either sync id.
- `conversation`, `command`, `reply`, `mutation`, `query`, `call`, `login`,
  `request`, `job`, `table` and `file` name the row or object of the same
  name. Model routes are split into `provider` and `model` wherever they are
  known.
- `instance` is this harmonyd replication member. `member` is a peer member.
- `outcome` is a stable lowercase enum (`completed`, `failed`, `cancelled`,
  `refused`, `skipped`, `accepted`, `answered`). `reason` is a short stable
  reason when one
  exists; it is never a dump of arguments or user text.
- The same id means the same entity in every subsystem. A reply id is not
  shortened differently in different events, and an owner is never hashed in
  one event and plain in another.

### Errors

Every failure event attaches the error as a typed value. KiraLog's journal
projection renders it through these fields:

| Field | Required | Meaning |
| --- | --- | --- |
| `error_kind` | yes | Stable machine category: `cancelled`, `refused`, `transport`, `status`, `service`, `storage`, `replication`, `configuration`, `schema`, `auth`, `rate_limited`, `unavailable`, `internal` |
| `error_type` | yes | The Swift type and case when one exists, such as `AIError.service` or `ReplicationError.timedOut` |
| `error` | yes | The exact human text: `LocalizedError.errorDescription` when present, otherwise `String(describing:)` |
| `status` | when applicable | The HTTP or provider status |
| `cause_type`, `cause` | when applicable | The next underlying error, rendered the same way |

Cancellation is `error_kind=cancelled`, never a successful outcome. A refusal
is not thrown away into its text: expected refusals use
`error_kind=refused` or a more specific stable kind. An implementation must not
flatten nested errors until only a vendor sentence remains.

### Secrets and redaction

The journal schema is an allowlist, not a filter applied after arbitrary text
is logged: an event may carry only the fields this document gives it. Error
construction follows the same rule. Code that turns a failure into an error
must not interpolate credentials, prompts, message text, memory text, file
contents, command text or mutation arguments into that error in the first
place.

KiraLog still runs a redactor over every rendered field and error as defense
in depth. The redactor replaces, with `<redacted>`:

- every secret value registered with it for the process: fixed account tokens,
  OAuth access and refresh tokens while a login uses them, provider API keys,
  client secrets and the Clerk secret key (`CLERK_SECRET_KEY`);
- the credential portion of a tunnel credential
  (`tunnel:<owner>:<device>:<key>` becomes
  `tunnel:<owner>:<device>:<redacted>`);
- the token portion of an `Authorization: Bearer …` header;
- cookie and `Set-Cookie` values.

Redaction never changes `error_kind`, `error_type` or `status`; `error` is the
exact human text after those substitutions. Headers themselves are not event
fields. A test canary that reaches the journal unredacted fails the changeset,
whether it arrived through a field, an error or a forwarded device line.

### Timings

The standard duration field is **`took_ms`**: a decimal integer number of whole
milliseconds, no unit suffix, measured with `ContinuousClock` and rounded down.
It is never negative; an operation under one millisecond may be `0`.

The existing `took=<Duration>` spelling (for example the search-backfill line)
is **not** the standard. It is human-readable but unstable and not machine
comparable. It migrates to `took_ms`. Existing phase fields such as
`queue_ms`, `prompt_ms`, `harness_ms` and `model_ms` keep their names because
they already follow the duration rule. A completion event that includes phase
fields also includes `took_ms` for the whole operation; `wait_ms` and
`work_ms` may describe queueing inside a larger operation.

These events require `took_ms`: every migration action; schema install;
catalog publication; startup and shutdown; sync session lifetime at its end;
every mutation application; every worker job and periodic refresh round; reply
claim-to-finish, first output, compaction and tool execution; every model
request, login refresh and tunnel request; every context export write; every
file upload or download that is logged. The inventory marks no exception for
them. A periodic wait or sleep is not an operation and has no duration.

For a `started`/`finished` pair, `took_ms` measures from the instant the
implementation emits `started` until the result is durable or the failure is
known. For a lifecycle event without a `started` row, it measures from the
operation's acceptance into harmonyd until the result is durable or the
failure is known. Rows that name another epoch — `reply.claimed`'s queue time,
`tunnel.call.claimed`'s wait time, `server.ready`'s process-start-to-readiness
time — use that epoch instead. A `failed` row uses the same epoch as its
success row. `wait_ms` is time accepted but not yet executing; `work_ms` is
time actively executing the message or mutation. They are phase measurements,
not a required arithmetic partition of `took_ms`.

## Levels and subsystems

Levels mean exactly this:

| Level | May contain |
| --- | --- |
| `critical` | The process cannot start or continue safely: bad required configuration, schema mismatch, database opening failure, a fatal service failure |
| `error` | An operation failed in a way that risks loss, corruption, stuck state or loss of service and needs operator attention |
| `warning` | An operation failed or degraded but harmonyd isolated, retried or preserved its state; every mutation failure is at least this level |
| `notice` | A rare significant transition that is not routine success, such as a replication leader change |
| `info` | One line for each operational lifecycle boundary: startup readiness, migration actions, session accept/refuse/end, user-meaningful mutations, replies, model requests, worker job completion |
| `debug` | Detailed state transitions, routine successes inside subsystems, slow-path detail and diagnostics useful when debugging one subsystem |
| `trace` | High-frequency diagnostics: stream chunks, keyboard/layout/frame events, progress updates, heartbeats, individual sync frames, per-round internals |

These may never be `info` or above, regardless of how important they seem in a
debugger:

- keystrokes, text selection, layout passes, frames, scrolling and other UI
  telemetry forwarded from a device;
- `harmony-device-log`, `harmony-tunnel-seen` and
  `harmony-tunnel-call-progress` mutation success;
- `harmony-reply-append`, `harmony-reply-parts`, `harmony-reply-renew`,
  `harmony-session-save`, `harmony-prompt-cache-pin`,
  `harmony-conversation-context` and `harmony-steering-take` mutation success;
- stream deltas/chunks, token usage updates, tunnel live output, heartbeats,
  subscription refreshes that changed nothing, and periodic lease renewal;
- `/health` HTTP requests.

The exact successful-mutation levels are: `harmony-device-log` is `debug`;
`harmony-tunnel-seen`, `harmony-tunnel-call-progress`, `harmony-reply-append`,
`harmony-reply-parts` and `harmony-reply-renew` are `trace`;
`harmony-session-save`, `harmony-prompt-cache-pin`,
`harmony-conversation-context` and `harmony-steering-take` are `debug`. Their
failures keep the mutation failure levels above.

The first two bullets are the fate of the existing per-keystroke offender:
high-frequency UI diagnostics are `trace` at their source. They are not
`debug` and they are never promoted by batching. A device subsystem's default
level is `info`, so trace and debug device telemetry does not reach the
server journal in normal operation. It can be seen only by explicitly setting
that device subsystem to `trace`; even then repeat suppression and the device
noise budget apply.

### Subsystem taxonomy

Subsystems are hierarchical, lowercase and dot-separated:

| Subsystem | Owns |
| --- | --- |
| `harmony.server` | process boot, configuration, listeners, readiness, service lifecycle, shutdown |
| `harmony.schema` | schema installation, upgrades, table rebuilds and backfills |
| `harmony.storage` | database opening, recovery, flush, compaction and maintenance |
| `harmony.replication` | group membership, elections, forwarding, entries and snapshots |
| `harmony.sync` | QUIC sync sessions, sync messages, subscriptions and transitions |
| `harmony.mutation` | generic mutation application and refusal |
| `harmony.auth` | Alight Account, Clerk, fixed-token and tunnel authentication checks outside a session lifecycle |
| `harmony.worker` | long-running worker service lifecycle |
| `harmony.reply` | reply claiming, streaming, stopping, recovery, tools and completion |
| `harmony.model` | model resolution, provider requests, login selection/refresh/usage and model-tunnel traffic |
| `harmony.model-signin` | browser model sign-ins |
| `harmony.models` | served-model and catalog refresh |
| `harmony.memory` | memory librarian jobs |
| `harmony.titles` | conversation title jobs |
| `harmony.tunnel` | Work tunnel calls, relays, jobs and pruning |
| `harmony.search-backfill` | message/conversation index backfill |
| `harmony.prices` | model price refresh |
| `harmony.app-catalog` | operator App catalog publication |
| `harmony.files` | HTTP file and App bytes |
| `harmony.web` | Parallel web search and fetch requests made as reply tools |
| `harmony.context-export` | recording sessions and request export writes |
| `harmony.device-logs` | the server's device-log printer itself |
| `device.<device>` | forwarded device lines; `device.ios` and `device.mac` today |

The default level is `info` for every subsystem. `HARMONY_LOG_LEVEL`, when
set to a valid level, remains the root default for compatibility.
`HARMONY_LOG_LEVELS` holds comma-separated prefix overrides,
`subsystem=level`; the longest matching prefix wins. Example:
`HARMONY_LOG_LEVELS=harmony.sync=debug,device.ios=trace`. An invalid level or
malformed override is a configuration error and prevents startup. Runtime
level changes through KiraLog take effect without restarting and use the same
longest-prefix rule. There is no `off` level: an operator may raise a
subsystem to `critical`, but may not make failures impossible to represent.

## Anti-trash

Anti-trash is part of emission, not advice to read logs differently.

### Repeat suppression

A repeat key is:

```text
subsystem + event + level + stable identity fields
```

A stable identity field is every field the event carries except measurements
and payload text. Measurements are millisecond durations, byte counts, row,
write, token, cost and other numeric counts, attempt ordinals, retry delays
and absolute times. Payload text is the variable `message` of a forwarded
device line and the free `error`/`cause` text; their classifications
(`error_kind`, `error_type`, `cause_type`, `status`, `reason`) do join the
key. Ids, names, enum values, booleans, owner/device/client correlation,
worker/service/tool names, table names, actions and outcomes are stable
identity. Repetition therefore means the same operational thing happening
again, not byte-identical formatting: a repeated error whose only difference
is its wall-clock text is the same repeat, while the same failure in two
workers or two files is not.

The mechanism is exact:

1. Each repeat key has a 60-second tumbling window opened by its first
   occurrence in that window.
2. The first three occurrences in the window are emitted normally.
3. The fourth and later occurrences are suppressed and counted. Their field
   values are not rendered.
4. When the window closes, exactly one summary is emitted if anything was
   suppressed: event `<original-event>.repeat_summary`, same subsystem and
   level as the original, the original stable identity fields,
   `suppressed=<count>` and `window_ms=60000`.
5. At shutdown, open windows with suppressed events flush the same summary
   before the logging pipeline closes.
6. Keys are remembered only while their window is open. At most 256 windows
   per subsystem are tracked. A new key beyond that cap is suppressed at once
   and counted in one `log.repeat_overflow` warning for that subsystem and
   window, with `suppressed=<count>` and `window_ms=60000`.

These events are vital and bypass repeat suppression: `server.boot`,
`server.config.loaded`, `server.config.invalid`, `server.startup.failed`,
`server.ready`, `server.shutdown.started`, `server.shutdown.finished`,
`schema.started`, `schema.finished`, `schema.failed`, and every
`schema.table.*` event. Nothing else is exempt.

### Noise budget

A subsystem's budget window opens at its first emitted event after the prior
window closed and closes exactly 60 seconds later. Budgets count events after
level filtering and repeat suppression. Vital events do not count against a
budget.

| Subsystem | Emitted-event budget per minute |
| --- | ---: |
| `device` and every child | 20 |
| `harmony.sync` | 600 |
| every other subsystem | 120 |

When a subsystem reaches its budget, further non-vital events in that window
are suppressed and counted. At the window's close exactly one
`log.budget_exceeded` warning is emitted in that subsystem with
`suppressed=<count>` and `window_ms=60000`. The budget event itself does not
count. Repeat summaries and budget summaries are distinct: one explains one
repeated event, the other explains a subsystem that is shouting.

Budgets are not a license to lose the first failure. The first occurrences
are emitted before suppression; after that the journal says precisely how
much was hidden instead of pretending the failure happened once.

The logging pipeline's own events are part of the inventory:

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `log.repeat_overflow` | warning | a subsystem has more than 256 active repeat keys | `suppressed`, `window_ms` |
| `log.budget_exceeded` | warning | a subsystem closes a window over budget | `suppressed`, `window_ms` |
| `<original-event>.repeat_summary` | the original level | a repeat window closes with suppressed occurrences | the original stable identity fields, `suppressed`, `window_ms` |

## Emission inventory

This inventory is exhaustive for harmonyd. In the tables, **level** is the
normal success level; failure rows say when they differ. Unless a row says
otherwise, completion events include `took_ms`, failure events attach the
typed error, and events include every correlation id they know. Fields named
in a row are mandatory in addition to those ids. `when known` means the field
is omitted only when the operation cannot yet establish that identity; it is
not discretion.

Each event is emitted on exactly one subsystem:

| Event prefix or event | Subsystem |
| --- | --- |
| `server.*` | `harmony.server` |
| `schema.*` | `harmony.schema` |
| `replication.*` | `harmony.replication` |
| `sync.*` | `harmony.sync` |
| `auth.*` | `harmony.auth` |
| `mutation.*` | `harmony.mutation` |
| `worker.*` | `harmony.worker` |
| `reply.*` | `harmony.reply` |
| `model.signin.*` | `harmony.model-signin` |
| every other `model.*` | `harmony.model` |
| `models.*` | `harmony.models` |
| `memory.*` | `harmony.memory` |
| `title.*` | `harmony.titles` |
| `tunnel.*` | `harmony.tunnel` |
| `search.backfill.*` | `harmony.search-backfill` |
| `prices.*` | `harmony.prices` |
| `app_catalog.*` | `harmony.app-catalog` |
| `web.*` | `harmony.web` |
| `file.*` | `harmony.files` |
| `recording.*`, `context_export.*` | `harmony.context-export` |
| `storage.*` | `harmony.storage` |
| `device.line` | `device.<device>` for that line |
| `device.lines_suppressed`, `device.print_failed` | `harmony.device-logs` |

A repeat or budget summary stays in the subsystem whose events it summarizes.
No inventory event uses a subsystem outside this mapping.

### Startup, configuration and service lifecycle

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `server.boot` | info | process start, before any fallible setup | `instance`, `pid` |
| `server.config.loaded` | info | environment parsed successfully | `instance`, `sync_port`, `http_host`, `http_port`, `replication_configured`, `clerk_configured`, `account_tokens_configured` (booleans, never values), `data_directory`, `files_directory`, `exports_directory` |
| `server.config.invalid` | critical | required configuration is missing or invalid | `setting`, `error` |
| `server.storage.opened` | info | database opened and recovered | `took_ms` |
| `server.filestore.opened` | info | file store root opened | `took_ms` |
| `server.tls.loaded` | info | sync certificate and key accepted | `server_name`, `took_ms` |
| `server.replication.bound` | info | replication UDP socket bound | `instance`, `port`, `members` (count), `member_ids`, `took_ms` |
| `server.sync.bound` | info | client sync QUIC socket bound | `port`, `took_ms` |
| `server.http.bound` | info | Hummingbird's HTTP listener is bound | `host`, `port`, `took_ms` |
| `server.setup.started` | info | leader-backed setup begins | `instance` |
| `server.catalog.published` | info | provider catalog publication finished | `providers`, `took_ms` |
| `server.owner.marked` | info | `HARMONY_OWNER` was marked | `owner`, `took_ms` |
| `server.claude_login_imported` | info | the one-time Claude import wrote a login | `owner`, `login`, `took_ms` |
| `server.claude_login_import_skipped` | debug | import was configured but unnecessary | `owner`, `reason` |
| `server.setup.finished` | info | schema, catalog and startup mutations completed | `took_ms` |
| `server.ready` | info | exactly once, after schema/catalog setup and after both sync and HTTP listeners are bound | `instance`, `sync_port`, `http_port`, `took_ms` |
| `server.startup.failed` | critical | startup cannot complete | `stage`, `error`, `took_ms` |
| `server.service.failed` | error | a long-running service ends in error | `service`, `error`, `took_ms` |
| `server.shutdown.started` | info | SIGTERM/SIGINT or graceful shutdown begins | `signal` when known |
| `server.service.stopped` | debug | one service stopped | `service`, `took_ms` |
| `server.shutdown.finished` | info | every service stopped and logs are about to flush | `took_ms` |

`server.ready`'s journal message is exactly:

```text
Server started and listening
```

Deploy tooling greps that exact capitalization. It may be followed by fields,
never preceded by another sentence on the same logical event. Hummingbird's
own `Server started and listening on …` line is not readiness: the logging
adapter must turn it into `server.http.bound` and must never emit Hummingbird's
original text. The exact sentence appears once per process, only for
`server.ready`.

### Schema migrations and setup

`schema.*` covers `HarmonySchema.install`, including `ProjectsUpgrade`, table
creation/recreation, obsolete-table removal and index backfills. A table that
already matches emits no `info` line of its own; `schema.checked` is `debug` and
the aggregate counts in `schema.finished` are enough.

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `schema.started` | info | schema installation begins | `tables` (number declared) |
| `schema.checked` | debug | installation finished checking without changing a table | `table`, `took_ms` |
| `schema.table.started` | info | a table-changing action begins | `table`, `action` (`create`, `rebuild`, `drop`, `upgrade`) |
| `schema.table.finished` | info | that action commits | `table`, `action`, `rows`, `took_ms` |
| `schema.table.failed` | error | that action fails | `table`, `action`, `error`, `took_ms` |
| `schema.backfill.started` | info | conversation or project index backfill begins | `table`, `index`, `rows` when known |
| `schema.backfill.finished` | info | that backfill commits | `table`, `index`, `rows`, `took_ms` |
| `schema.backfill.failed` | error | that backfill fails | `table`, `index`, `error`, `took_ms` |
| `schema.finished` | info | installation or verification completes | `created`, `rebuilt`, `dropped`, `backfilled_rows`, `took_ms` |
| `schema.failed` | error | installation fails, including an incompatible existing schema | `error`, `took_ms` |

A fresh database therefore logs one bounded pair per created table, not one
line per column or row. An already-current database logs only
`schema.started` and `schema.finished` at `info`.

### Replication

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `replication.member.connected` | info | a peer connection authenticates | `member`, `took_ms` |
| `replication.member.disconnected` | info | a peer connection ends | `member`, `outcome`, `took_ms`, `reason` when not clean |
| `replication.member.refused` | info | a peer is refused before joining | `member` when known, `reason`, `took_ms` |
| `replication.role.changed` | notice | this member changes role or learns a leader | `instance`, `role`, `term`, `leader` when known |
| `replication.leader.ready` | info | a leader has applied every earlier entry and can serve leader writes | `instance`, `term`, `took_ms` |
| `replication.live_members.changed` | info | the leader's live-member set changes | `members` (count), `member_ids` |
| `replication.entry.appended` | debug | the leader appends an entry | `index`, `term`, `writes`, `batch_bytes`, `took_ms` |
| `replication.entry.applied` | debug | this member applies an entry | `index`, `term`, `writes`, `took_ms` |
| `replication.forwarded` | debug | a follower forwards a mutation/change to the leader | `member`, `kind`, `took_ms` |
| `replication.forward.failed` | warning | forwarding fails or the leader refuses | `member` when known, `kind`, `error`, `took_ms` |
| `replication.snapshot.started` | info | snapshot send/apply begins | `member`, `index`, `size_bytes` when known |
| `replication.snapshot.finished` | info | snapshot send/apply completes | `member`, `index`, `size_bytes`, `took_ms` |
| `replication.snapshot.failed` | error | snapshot send/apply fails | `member`, `index` when known, `error`, `took_ms` |
| `replication.tick.failed` | error | the replication timer tick fails | `error`, `took_ms` |

Election/heartbeat internals are `trace`; only the transitions above are
operational.

### Sync sessions and messages

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `sync.session.accepted` | info | `hello` authenticates and a session opens | `owner`, `auth_method` (`alight`, `clerk`, `token`, `tunnel`), `device` for tunnel, `client`, `connection`, `replaced`, `took_ms` |
| `sync.session.refused` | info | `hello` or a later protocol transition is refused | `reason`, `auth_method` when known, `owner` when authenticated enough to know it, `device` for tunnel, `client` when present, `took_ms` |
| `sync.session.ended` | info | an accepted session ends cleanly or by peer close | `owner`, `client`, `connection`, `outcome`, `took_ms`, `messages`, `rows` |
| `sync.session.failed` | warning | the session ends because reading, writing or the engine failed | `owner`, `client` and `connection` when known, `error`, `took_ms` |
| `sync.message` | debug | any non-heartbeat sync message is processed under the slow threshold | `kind`, `name` for subscribe/mutate, `wait_ms`, `work_ms`, `took_ms`, `rows` |
| `sync.message.slow` | info | a non-heartbeat sync message takes at least 50 ms | the same fields, plus `mutation` when the message is a mutation or `query` when it carries one |
| `sync.message.failed` | warning | the engine throws while processing a message | `kind`, `name` when known, `error`, `wait_ms`, `work_ms`, `took_ms` |
| `sync.subscribe` | debug | a subscription is added or replaced | `owner`, `client`, `query`, `name`, `ranges`, `took_ms` |
| `sync.transition.failed` | warning | a subscription refresh or transition cannot be built and closes the session | `owner`, `client`, `query` when known, `error`, `took_ms` |

Heartbeats emit nothing. Authentication success is logged once as part of
`sync.session.accepted`; it is not repeated for each frame. Refusals are
`info` even when expected, because they are security-relevant and bounded by
repeat suppression. Credentials never appear.

### Authentication outside sync sessions

HTTP file/App authentication uses these events rather than duplicating the
sync session events. `channel` is `http-file` or `http-app`.

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `auth.checked` | debug | credentials authenticate outside a sync session | `owner`, `auth_method`, `device` for tunnel, `channel`, `took_ms` |
| `auth.refused` | info | credentials are invalid, unknown or not acceptable outside a sync session | `auth_method` when known, `device` for tunnel, `channel`, `reason`, `took_ms` |
| `auth.check_failed` | warning | authentication cannot be completed because its verifier, directory or network failed | `auth_method` when known, `channel`, `error`, `took_ms` |

### Mutations

The generic mutation inventory applies to client and server-owned mutations.
It records application, not argument contents.

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `mutation.applied` | normally info | a mutation function answers and its result batch commits | `mutation`, `caller` (`client` or `server`), `owner`, `client` when a client called, `outcome=answered`, `writes`, `wait_ms`, `work_ms`, `took_ms` |
| `mutation.failed` | warning | a mutation function fails or refuses; the failed-result batch commits | the same correlation fields, plus `error`, `wait_ms`, `work_ms`, `took_ms` |
| `mutation.store_failed` | error | the result batch, storage or replication fails after the function ran | the same correlation fields, plus `error`, `wait_ms`, `work_ms`, `took_ms` |
| `mutation.skipped` | debug | an already-applied client mutation is answered `skipped` without running again | `mutation`, `caller`, `owner`, `client`, `outcome=skipped`, `took_ms` |
| `mutation.refused` | warning | ordering, access or protocol rules reject it before running | `mutation` when decoded, `owner` and `client` when known, `reason`, `took_ms` |
| `mutation.forwarded` | debug | a follower forwards it to the replication leader | `mutation`, `caller`, `owner`, `member`, `took_ms` |

Successful client-originated mutations are `info` except the high-frequency
ones named in Level discipline, which are `debug` or lower. Successful
server-owned worker mutations are `debug` because their domain event (reply,
memory, tunnel, schema and so on) tells the operation's story. Failure is
never lowered by that classification: `mutation.failed` is always at least
`warning`, is deduplicated by repeat key, and never carries arguments.

### Worker services

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `worker.started` | info | a long-running worker enters its run loop | `worker` |
| `worker.stopped` | info | it leaves the loop normally or by cancellation | `worker`, `outcome`, `took_ms` |
| `worker.failed` | error | it leaves the loop through an error | `worker`, `error`, `took_ms` |
| `worker.scan_failed` | warning | a worker cannot read the queue or state it scans; the scan is retried | `worker`, `error`, `took_ms` |

`worker` is one of `reply`, `model-sign-in`, `search-backfill`,
`served-models`, `prices`, `app-catalog`, `memory` or `device-logs`.

### Replies

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `reply.claimed` | info | a worker wins a queued reply command | `owner`, `conversation`, `command`, `reply`, `provider`, `model`, `queue_ms`, `attachments`, `took_ms` |
| `reply.first_output` | info | the first visible model output arrives | `owner`, `conversation`, `reply`, `provider`, `model`, `queue_ms`, `prompt_ms`, `harness_ms`, `model_ms`, `took_ms` |
| `reply.completed` | info | the reply settles as sent | `owner`, `conversation`, `command`, `reply`, `rounds`, `input_tokens`, `output_tokens`, `cost_micros` when known, `took_ms` |
| `reply.cancelled` | info | the reply settles as cancelled | `owner`, `conversation`, `command`, `reply`, `rounds`, `took_ms` |
| `reply.failed` | warning | the reply settles as failed | the same ids, plus `provider`/`model` when known, `error`, `rounds`, `took_ms` |
| `reply.recovered` | warning | expired work is requeued or settled by recovery | `owner`, `conversation`, `command` and `reply` when known, `recovered`, `took_ms` |
| `reply.stop.completed` | info | a queued stop completes | `owner`, `conversation`, `command`, `took_ms` |
| `reply.claim.failed` | warning | claiming fails and the command remains queued | `command`, `error`, `took_ms` |
| `reply.lease_renewal.failed` | warning | one renewal write fails | `reply`, `error`, `took_ms` |
| `reply.flush.failed` | error | durable stream text/parts cannot be flushed | `reply`, `error`, `took_ms` |
| `reply.finish.failed` | error | settlement fails, leaving recovery to finish it | `reply`, `error`, `took_ms` |
| `reply.transcript.failed` | warning | an agent transcript cannot be loaded or saved; the reply may lose continuity | `reply` when the operation belongs to one, `session` for an agent-session transcript, `operation` (`load`, `save`), `error`, `took_ms` |
| `reply.stop.failed` | warning | a stop cannot be checked or completed and remains queued | `command`, `operation` (`check`, `complete`), `error`, `took_ms` |
| `reply.parent_report.failed` | warning | a sub-agent cannot report to its parent | `conversation`, `error`, `took_ms` |
| `reply.attachment.unreadable` | warning | an attachment reaches the model only as a note | `owner`, `conversation`, `reply`, `file`, `error`, `took_ms` |
| `reply.context_compacted` | info | history compaction finishes or falls back | `owner`, `conversation`, `reply`, `removed_messages`, `summary` (boolean), `took_ms` |
| `reply.context_compaction_failed` | warning | summary generation failed and bounded excerpt fallback was used | `owner`, `conversation`, `reply`, `error`, `took_ms` |
| `reply.tool.finished` | debug | one tool call answers | `owner`, `conversation`, `reply`, `tool`, `round`, `took_ms` |
| `reply.tool.failed` | debug | a tool answers an error to the model | the same fields plus `error`, `took_ms` |
| `reply.tool.output` | trace | live tool output is emitted | `owner`, `conversation`, `reply`, `tool`, `chunk_bytes` |

`reply.first_output.took_ms` is send-to-first-output time, so the existing
phase fields add up in context. Final `took_ms` is claim-to-settlement time.

### Model resolution, requests, logins and model tunnel

These events cover direct egress now and tunnel egress as DATA.md specifies it;
`egress` is `server` or `tunnel`, and tunnel events also carry `device` and
`machine` when known. A model list uses the same request events with
`kind=models`.

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `model.unavailable` | warning | a requested route cannot resolve | `owner` when known, `provider`, `model`, `error` |
| `model.request.started` | info | one provider HTTP request is about to leave harmonyd's control | `kind`, `owner`, `conversation` and `reply` for a reply request or `job` for a worker job when known, `provider`, `model`, `round`, `attempt`, `egress` |
| `model.request.completed` | info | the provider response is fully handed to the AI SDK | the same ids, plus `status`, `response_bytes` when known, `took_ms` |
| `model.request.failed` | warning | login selection, tunnel selection, the request or the response stream fails | the same ids, plus `login`/`device` when chosen, `status` when present, `error`, `took_ms` |
| `model.request.retrying` | info | the harness will retry a retryable failure | the same ids, plus `next_attempt`, `delay_ms`, `error` |
| `model.login.selected` | debug | rotation or affinity chooses a login | `owner`, `provider`, `login`, `reason` (`rotation`, `affinity`, `fallback`, `harmony`) |
| `model.login.limited` | info | a provider marks a login out of usage | `owner`, `provider`, `login`, `until` when known |
| `model.login.usage_save_failed` | warning | usage windows or the limited mark cannot be saved | `owner`, `provider`, `login`, `error`, `took_ms` |
| `model.login.refresh.started` | info | an OAuth token refresh begins | `owner`, `provider`, `login`, `reason` (`expiring`, `rejected`) |
| `model.login.refresh.completed` | info | refreshed tokens are saved | `owner`, `provider`, `login`, `took_ms` |
| `model.login.refresh.failed` | warning | refresh fails | `owner`, `provider`, `login`, `error`, `took_ms` |
| `model.tunnel.connected` | info | a model-tunnel stream becomes usable | `owner`, `device`, `machine`, `connection`, `took_ms` |
| `model.tunnel.disconnected` | info | that stream ends | `owner`, `device`, `machine`, `connection`, `outcome`, `took_ms`, `reason` when not clean |
| `model.tunnel.unavailable` | warning | a request needs the tunnel and no online computer can serve it | `owner`, `provider`, `model`, `reason` |
| `model.tunnel.request.started` | info | a request is sent down one computer's stream | `owner`, `device`, `machine`, `provider`, `model`, `login`, `round`, `attempt` |
| `model.tunnel.request.completed` | info | the computer's raw response finishes streaming back | the same fields, plus `status`, `response_bytes`, `took_ms` |
| `model.tunnel.request.failed` | warning | the computer or stream fails the request | the same fields, plus `error`, `took_ms` |
| `model.tunnel.retry` | info | the request moves to another online computer or login | `owner`, `device` and `machine` of the next target, `provider`, `model`, `login`, `reason` |

Model-tunnel authentication is not separate truth from sync authentication:
the tunnel's sign-in appears in `sync.session.accepted` or
`sync.session.refused` with `auth_method=tunnel`, and the dedicated stream's
open failure appears as `model.tunnel.request.failed` or
`model.tunnel.disconnected`. Neither event ever carries the tunnel key.

### Browser model sign-ins

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `model.signin.request.opened` | info | the authorize URL is written | `owner`, `provider`, `request`, `took_ms` |
| `model.signin.request.exchanging` | debug | a valid callback enters token exchange | `owner`, `provider`, `request` |
| `model.signin.request.linked` | info | tokens are verified and the login is saved | `owner`, `provider`, `request`, `login`, `replaced`, `took_ms` |
| `model.signin.request.failed` | info for user/provider refusal, warning for server or network failure | the request settles failed | `owner`, `provider`, `request`, `error`, `took_ms` |
| `model.signin.failure_save_failed` | error | even the failed state cannot be written | `owner`, `provider`, `request`, `error`, `took_ms` |
| `model.signin.scan_failed` | error | waiting requests cannot be read | `error`, `took_ms` |

The email, verifier, state, nonce, code, tokens and client secret never enter
any field. `replaced` says whether an existing login for the same provider
account kept its id.

### Memory, titles, search, catalog and upkeep jobs

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `memory.job.started` | debug | one librarian job begins | `owner`, `job`, `conversation` for `mine` |
| `memory.job.finished` | info | it completes | `owner`, `job`, `facts` for a `mine` job, `pages` for `consolidate` or `organize`, `took_ms` |
| `memory.job.failed` | warning | it fails and is dropped | `owner`, `job`, `error`, `took_ms` |
| `memory.voice_scan.failed` | warning | the personality scan cannot read memory | `error`, `took_ms` |
| `title.started` | debug | a conversation title job begins | `owner`, `conversation`, `reply`, `timing` |
| `title.attempt_failed` | debug | one title model attempt fails | `owner`, `conversation`, `attempt`, `provider`, `model`, `error`, `took_ms` |
| `title.finished` | info | the job ends with a title accepted or none usable | `owner`, `conversation`, `written`, `attempts`, `took_ms` |
| `title.failed` | warning | the job cannot finish because reading/writing failed | `owner`, `conversation`, `error`, `took_ms` |
| `search.backfill.owner_started` | info | one owner's backfill begins | `owner` |
| `search.backfill.owner_finished` | info | one owner's index is complete | `owner`, `took_ms` |
| `search.backfill.failed` | warning | the backfiller stops early | `owner` when known, `error`, `took_ms` |
| `models.refresh.started` | info | a served-model refresh round begins | `logins` |
| `models.refresh.finished` | info | the round ends | `logins`, `succeeded`, `failed`, `took_ms` |
| `models.login_listed` | debug | one login's model list is saved | `owner`, `provider`, `login`, `models`, `took_ms` |
| `models.list_failed` | warning | one login's list cannot be fetched or saved; the old list is kept | `owner`, `provider`, `login`, `error`, `took_ms` |
| `prices.read` | info | model prices refresh successfully | `models`, `took_ms` |
| `prices.failed` | warning | the refresh fails and old prices stay | `error`, `retry_ms`, `took_ms` |
| `app_catalog.published` | info | operator Apps publish with a change | `apps`, `changed`, `took_ms` |
| `app_catalog.failed` | warning | reading or publishing fails | `error`, `took_ms` |

`search.backfill.owner_finished` replaces the existing `took=` duration string
with `took_ms`; there is no compatibility alias.

### Web tools

Parallel search/fetch failures are returned to the model, but they are still
operational external-dependency events. Because they are subordinate to one
tool call, success is `debug`; failure is `warning` and repeat-suppressed
like every other repeated failure.

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `web.request.started` | debug | a Parallel search or extract request begins | `owner`, `conversation`, `reply`, `tool`, `round` |
| `web.request.completed` | debug | the provider answers usable results | the same ids, plus `status`, `result_bytes`, `took_ms` |
| `web.request.failed` | warning | the request fails, answers an error status or returns unreadable results | the same ids, plus `status` when present, `error`, `took_ms` |

### Work tunnel calls and jobs

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `tunnel.call.queued` | info | the worker creates a call for a computer | `owner`, `device`, `machine`, `conversation`, `call`, `tool`, `timeout_ms` |
| `tunnel.call.claimed` | info | the computer's agent claims it | `owner`, `device`, `machine`, `call`, `tool`, `wait_ms` |
| `tunnel.call.progress` | trace | live output progresses | `owner`, `device`, `call`, `output_bytes` |
| `tunnel.call.finished` | info | the agent finishes it | `owner`, `device`, `machine`, `conversation`, `call`, `tool`, `outcome`, `output_bytes`, `loaded_tools`, `took_ms` |
| `tunnel.call.cancelled` | info | the worker or person cancels it | `owner`, `device`, `call`, `reason`, `took_ms` |
| `tunnel.call.late` | warning | timeout plus grace passes without an answer | `owner`, `device`, `machine`, `conversation`, `call`, `tool`, `timeout_ms`, `took_ms` |
| `tunnel.call.cancel_failed` | warning | the cancellation mutation fails | `owner`, `device`, `call`, `error`, `took_ms` |
| `tunnel.relay.queued` | info | one machine forwards a host call to another | `owner`, `device` (source), `machine` (target), `call`, `conversation` when present, `timeout_ms` |
| `tunnel.calls.pruned` | info | a prune pass deletes one or more ended/unreadable calls | `calls`, `took_ms` |
| `tunnel.calls.prune_failed` | warning | a prune pass fails | `error`, `took_ms` |
| `tunnel.device.seen` | trace | a tunnel heartbeat mutation succeeds | `owner`, `device`, `took_ms` |

A call's `took_ms` is creation-to-terminal-state time when the terminal state
is known; `wait_ms` on claim is queue time. Progress and heartbeats are never
`info`.

### HTTP files and context export

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `file.uploaded` | info | an attachment/app file upload commits | `owner`, `file`, `size_bytes`, `took_ms` |
| `file.downloaded` | debug | a file or App version download finishes streaming | `owner`, `file`, `size_bytes`, `took_ms` |
| `file.request.refused` | debug | bad credentials, bad key, missing file or oversized upload is answered | `owner` when known, `file` when parsed, `status`, `reason`, `took_ms` |
| `file.request.failed` | warning | the store or server fails a file request | `owner` and `file` when known, `status`, `error`, `took_ms` |
| `recording.started` | info | a context export session starts or continues | `owner`, `session` |
| `recording.stopped` | info | recording stops | `owner`, `session`, `took_ms` |
| `context_export.written` | debug | one model request export file commits | `owner`, `session`, `conversation`, `round`, `size_bytes`, `took_ms` |
| `context_export.failed` | warning | the export state cannot be read or a file cannot be written; the reply continues | `owner`, `session`, `conversation` and `round` when known, `error`, `took_ms` |

`/health` emits nothing. Successful downloads are `debug` because app and
attachment reads can be frequent; uploads are user-meaningful writes and stay
`info`.

### Storage and maintenance

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `storage.flush` | debug | a memtable flush commits | `flushed_bytes`, `took_ms` |
| `storage.compaction` | debug | a compaction commits | `input_bytes`, `output_bytes`, `took_ms` |
| `storage.maintenance_failed` | error | background maintenance fails | `operation`, `error`, `took_ms` |
| `storage.recovery` | warning | opening had to recover or discard partial state | `operation`, `size_bytes` when known, `took_ms` |
| `storage.verify_failed` | error | a verification pass finds corrupt state | `error`, `took_ms` |
| `storage.damage_found` | error | KwiftDB finds a damaged table (opening, compacting or scrubbing) and works around it | `table`, `level`, `kind` (`filter`, `unavailable`, `blocks`), `error`, `repair` |
| `storage.scrub.finished` | info | the scrub finished reading every table, once a day | `tables`, `damaged`, `took_ms` |

Routine successful maintenance is `debug`; failures are operational because
the database of record depends on them.

A damaged table never stops harmonyd: an unreadable filter is read around
and fixed by the next compaction that takes the table; a table that cannot be
read fails only the requests that reach its keys, and compaction leaves it
alone until `harmony-database-repair salvage` replaces it (docs/DATA.md,
Repairing damaged tables). Every table KwiftDB writes is read back before it
enters the manifest, and the `storage-health` service reads every table once
a day, so damage is reported before a request trips on it. A failed flush or
compaction is retried after a pause that doubles up to ten minutes.

### Device logs

| Event | Level | Emitted when | Required fields |
| --- | --- | --- | --- |
| `device.line` | the line's original level | one forwarded device line passes that device subsystem's level and budgets | `owner`, `device`, `label` |
| `device.lines_suppressed` | debug | a read/delete batch omitted lines because of level, repeat or budget filtering | `owner` when shared, `device`, `suppressed`, `reason` |
| `device.print_failed` | error | waiting lines cannot be read, written or deleted | `error`, `took_ms` |

`device.line`'s message is the device's original message and its subsystem is
`device.<device>`. The server does not rewrite it into an operational event.
Device log rows are still consumed and deleted as DATA.md specifies; level
filtering means they entered the logging pipeline and were not projected,
not that rows were secretly discarded. Device sources must classify
high-frequency UI diagnostics as `trace`; the server must not promote them.

## Existing logging migration

The implementation changeset migrates every existing harmonyd logging path;
it does not layer KiraLog on top and leave a second truth behind.

1. Every direct `swift-log` call site in `Server/Sources` is either mapped to
   one inventory event or deleted as redundant. No `print` remains in
   harmonyd's operational path.
2. Shared libraries may keep `swift-log` for other processes, but inside
   harmonyd their output passes through one adapter controlled by KiraLog.
   The adapter assigns the subsystem taxonomy and filters third-party chatter.
   KwiftDB sync/replication events use the inventory above rather than the
   current free-form "sync message" text.
3. Hummingbird's startup line is rewritten as specified in `server.ready`.
   Other Hummingbird lifecycle lines map to `harmony.server` or
   `harmony.files`; request-per-connection noise does not pass through.
4. Metadata migrations are exact: `account` → `owner`, `by` →
   `auth_method`, `ms` → `took_ms`, `took` → `took_ms`, and failure strings
   become typed error attachments. `queue_ms`, `prompt_ms`, `harness_ms`,
   `model_ms`, `wait_ms` and `work_ms` remain phase fields.
5. `HARMONY_LOG_LEVEL=debug` remains the compatibility way to make sync
   message detail visible. New per-subsystem configuration uses
   `HARMONY_LOG_LEVELS`; there is no second bespoke filtering mechanism.
6. Device forwarding keeps the original level and label but stops forcing
   every forwarded line through at trace. The server-side subsystem default
   and the source-side level discipline do the filtering.
7. After migration, `journalctl -u harmonyd -p err` counts real typed errors.
   A warning or error outside the inventory is a bug in the implementation,
   not an acceptable legacy remnant.

### Apple framework noise

SwiftTLS and SwiftNetwork messages do not originate as typed events in
harmonyd and do not pass through swift-log/KiraLog. They therefore cannot be
filtered reliably at emission by application code. Intercepting the process's
stdout/stderr file descriptors to strain them is forbidden: it is fragile,
breaks the one-line journal contract and can swallow real output.

The answer is read-time filtering. Log-reading tooling (`harmony server
logs` and health/error summaries) filters framework noise by the framework's
own subsystem/category when structured journal fields carry them, and by the
line prefixes `SwiftTLS`, `SwiftNetwork`, `[SwiftTLS]` and `[SwiftNetwork]`
when only text remains. Filtering never removes lines under a `harmony.*` or
`device.*` subsystem. The health command's error count applies the same
filter, so framework chatter cannot make a healthy deploy look broken. If a
future supported OS/logging setting disables the noise before emission, that
setting may be added, but this specification does not depend on one existing.

## Verification

The implementation changeset proves compliance; it does not ask reviewers to
trust it.

### Automated tests

The changeset includes focused tests for each of these:

1. **Schema rendering.** A typed event renders one line with stable field
   order, escaped one-line errors and integer `took_ms`.
2. **Repeat suppression.** With a controllable clock, five identical warnings
   in one minute emit the first three and exactly one
   `.repeat_summary` with `suppressed=2 window_ms=60000`; changed correlation
   ids form separate keys.
3. **Budget.** A test subsystem emits only its budgeted count, then exactly
   one `log.budget_exceeded` with the correct `suppressed`.
4. **Levels.** Trace device telemetry is absent at default level, present only
   when the exact device subsystem is set to `trace`, and never promoted to
   info.
5. **Error typing.** A nested provider failure carries `error_kind`,
   `error_type`, `error`, `status` and the underlying cause fields.
6. **Secret scan.** A sign-in and model request test uses canary credential
   strings; the captured journal contains neither canary nor any
   `Authorization` value.
7. **Mutation failure.** A mutation that throws produces `mutation.failed` at
   warning or higher, with the mutation name, owner correlation and integer
   timings, and no arguments.

### Boot transcript

A boot test uses a temporary database already at the current schema, no
client traffic and no pending work. At default levels its journal contains
this ordered subsequence exactly once each:

```text
server.boot
server.config.loaded
server.storage.opened
server.filestore.opened
server.tls.loaded
server.sync.bound
server.http.bound
server.setup.started
schema.started
schema.finished
server.catalog.published
server.setup.finished
server.ready — message exactly "Server started and listening"
```

In a replication group, `server.replication.bound` appears after
`server.tls.loaded` and before `server.sync.bound`. Optional configured work
(`server.owner.marked`, `server.claude_login_imported`) appears before
`server.setup.finished`. There are no `schema.table.*` lines for an unchanged
schema, no Hummingbird startup line outside `server.http.bound`, and exactly
one occurrence of the exact readiness sentence in the whole process journal.

### Migration transcript

A migration test starts from a fixture needing one supported table rebuild.
Its schema events are exactly this sequence at `info` or above:

```text
schema.started
schema.table.started action=rebuild table=<table>
schema.table.finished action=rebuild table=<table> rows=<count> took_ms=<integer>
schema.finished rebuilt=1 took_ms=<integer>
```

A backfill fixture likewise produces `schema.backfill.started` and
`schema.backfill.finished` with the table/index names, row count and integer
`took_ms`. An incompatible schema produces `schema.failed` and
`server.startup.failed` with typed errors; it never logs a partial success.

### Operational transcript

A scripted end-to-end local run signs in one fixed-token client, applies one
successful mutation and one failing mutation, runs one mock-model reply and
stops. The captured journal at default level contains this ordered
subsequence for that operation:

```text
sync.session.accepted auth_method=token owner=<owner>
mutation.applied mutation=<successful-mutation> outcome=answered took_ms=<integer>
mutation.failed mutation=<failing-mutation> error_kind=<kind> took_ms=<integer>
reply.claimed owner=<owner> conversation=<conversation> reply=<reply> queue_ms=<integer>
model.request.started kind=reply egress=server provider=<provider> model=<model> round=1 attempt=1
reply.first_output reply=<reply> queue_ms=<integer> prompt_ms=<integer> harness_ms=<integer> model_ms=<integer> took_ms=<integer>
model.request.completed kind=reply status=<status> took_ms=<integer>
reply.completed reply=<reply> rounds=1 took_ms=<integer>
sync.session.ended outcome=clean took_ms=<integer>
```

The same capture contains no `harmony-reply-append`,
`harmony-reply-renew`, `harmony-session-save` or heartbeat line at `info` or
above; those successes remain below the default level. Every duration in the
capture matches `^[a-z_]+_ms=[0-9]+$` as a field projection. The mock provider
may make exact token counts zero, but the fields are present.

### Timing audit

The implementation includes a test or lint over the typed event definitions:
every event this document requires to time an operation declares `took_ms`,
and no event declares the legacy `took` or bare `ms` field. The audit also
rejects a duration rendered as Swift's human `Duration` description
(`1.2 seconds`, for example) in the journal projection.

### Review evidence

The implementation request includes the captured boot transcript, migration
transcript, operational transcript and suppression test output. Reviewing the
request means checking those captures against this document, not only reading
the code. A later behavior change that intentionally alters an event first
lands a revision to this specification, then the implementation follows it.

