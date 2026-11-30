# Public hooks

Status: specified on 2026-11-30 from the owner's request.

A **hook** is how another service asks Harmony to do something on a
person's or an organization's behalf. The first hook is **review**: "review
changeset X of repository Y", which starts a Harmony code review
(REVIEW.md). Cairn calls it on every pushed revision, as the person who
pushed.

## Transport: a hook is a function over sync

Harmony has no HTTP API for its data (AGENTS.md), and hooks do not add one.
A caller service is a KwiftDB sync client like the apps: it opens a session
to `harmonyd` over QUIC (KiraDB spec section 8, `KwiftDBQUIC`), says
`hello` with a delegation token as its credentials, and calls the hook's
mutation. What makes a hook session different from an app's:

- **Credentials.** A token that starts with `adt1.` is an Alight
  delegation token (infrastructure/alight-cloud-services/docs/DELEGATION.md),
  verified offline against Alight Account's delegation keys
  (`ALIGHT_DELEGATION_KEYS_URL`, cached; an unknown key id refetches at most
  once a minute): the signature, `audience` = `harmony`, `expires` with 10
  seconds' leeway, and `actor` in `HARMONY_HOOK_CALLERS`. The session's
  identity is the Harmony account the token's `subject` is linked to in
  `account_identities` (DATA.md, Rules, Sign-in), exactly as if the person
  had signed in. A subject with no Harmony account is refused
  (`no-harmony-account`): a hook never creates an account.
- **Only hooks.** A hook session can call only the hook functions its
  token's scopes name (`harmony:hooks.review` → `harmony-hook-review`). It
  opens no query, so no app data is ever sent over it, and every other
  function is refused (`hook-scope`). `authenticate` answers the identity
  with the session's scopes; the function registry checks them.
- **Short.** The session lives as long as the token (10 minutes) and the
  caller closes it after its calls; a caller keeps no session open.

Results go back to the caller the way the caller's own API takes them
(Cairn: its HTTPS API, below). That is the caller's boundary and its own
wire contract; Harmony still serves nothing but sync.

## The review hook

`harmony-hook-review`, arguments `HookReviewRequest`:

| Field | Is |
| --- | --- |
| `hook` | The caller's idempotency key, at most 200 characters: Cairn sends `cairn:<repository>:<changeset>:<revision>` |
| `system` | The version control system, `cairn` |
| `repository`, `change`, `revision` | What to review: the repository's stable id in the system (Cairn's repository id, never its name, so a rename such as `tessera` → `alight/alight` changes nothing), `1457`, `3` |
| `callback` | Where the result goes: `url` (must start with one of the actor's registered callback origins, `HARMONY_HOOK_CALLERS`), `capability` (a secret the caller minted for this revision only; stored server-only and never synced to an app) |
| `at` | The caller's clock, ms |

It is refused unless the token's `resource` is the repository's ARN in the
system (`arn:alight:cairn:<organization>:repository/<repository>`), its
scopes include `harmony:hooks.review`, and its `actor` is the system's
registered caller (`cairn` for `cairn`). Answers `HookReceipt`: `hook`,
`review` (the `code_reviews` id), `state`, and `duplicate` (true when this
`hook` was seen before).

What it does, in one write:

1. **Idempotency.** `hook_requests` (`owner, hook`) holds every hook the
   account received. A repeated `hook` answers the stored receipt and
   changes nothing, however often it is retried.
2. **Supersede.** A running review of the same change (`system`,
   `repository`, `change`) for an older revision is failed with "Superseded
   by revision <n>." and its sessions are stopped, so a quick second push
   does not pay for reviewing the first.
3. **Request.** It records a `requested` review exactly as
   `harmony-review-request` does (REVIEW.md, Requesting a review), with
   the account's settings, plus `origin` (`HookOrigin`: `hook`, the
   caller `actor`, `organization`, `seat`, `subject`, `callback`). Without
   review settings or a Work folder it is still recorded, and fails at once
   with the reason, which the callback then carries back (the person sees
   in Cairn why Harmony could not review).

### The pipeline for a hook review

The pipeline is REVIEW.md's, with two differences for a review that has a
hook `origin`:

- **Snapshot from the caller.** The worker reads the change from the
  caller with the capability instead of calling the adapter on the Work
  folder's computer: Cairn's `GET /api/repos/{repo}/changesets/{id}/revisions/{rev}/review-snapshot`
  answers the revision as REVIEW.md's `ChangeSnapshot`. A snapshot no
  longer at the latest revision answers `superseded`.
- **Publish to the caller.** The decision goes to the callback instead of
  `vcs.publish`; the reviewer and judge sessions still run in the
  account's Work folder as before.

### Results back to Cairn

`POST <callback url>` with `Authorization: Capability <capability>` and the
`HookReviewResult`: `review`, `revision`, `state` (`running`, `waiting`
with the reason, `published`, `failed` with the failure), and, once
decided, the `ReviewDecision` and the sessions' titles. It is JSON because
Cairn's API is JSON. Harmony sends one on every state change; the worker
retries a failed send after 30 seconds, 2, 8 and 32 minutes, as for
publishing. Cairn applies a result at most once per (`review`, `state`) and
answers `superseded` when the revision is no longer the changeset's latest;
the review then ends `published` with that outcome.

Cairn records a decided result as it records reviews today, under its
synthetic reviewer `agent:harmony-review`: the `AiReview` row of the
revision (state, summary, findings), each finding with a line as a line
comment, the decision as one comment, and with `approve` the reviewer's
approval of the revision, after which the ordinary lander takes over.
Whether landing *requires* that approval is the repository's Harmony gate
(REVIEW.md, Gating landing), off for the monorepo (`alight/alight`) until the owner turns it on.

## Cairn's side

Cairn's `HarmonyReview.swift` today scans every repository's active
changesets every three seconds and sends a prompt with a clipped diff
straight to Harmony's `/v1/responses`, under one server-wide token. It is
replaced by the hook:

- **On push.** Recording a revision writes one row to Cairn's hook outbox
  (`harmony-hook-outbox`, keyed by due time then `(repo, changeset,
  revision)`) in the same write. Nothing scans repositories.
- **Dispatch.** A dispatcher (one per cluster, by rendezvous ownership as
  today) reads the outbox's due range, asks Alight Account for a delegation
  token for the pusher (`subject` from the pusher's Alight link, the
  repository's ARN, scope `harmony:hooks.review`), mints the revision's
  result capability (32 random bytes, kept as its SHA-256 on the
  `AiReview` row), opens a hook session and calls `harmony-hook-review`.
  On a refusal it records the `AiReview` as `failed` with Harmony's reason;
  on a transport error it moves the row's due time back by 15 seconds,
  doubling to 5 minutes.
- **Results** arrive at `POST /api/repos/{repo}/changesets/{id}/revisions/{rev}/harmony-review`,
  checked against the capability, and are applied as above.
- `CAIRN_HARMONY_TOKEN` and `CAIRN_HARMONY_REVIEW_MODEL` go; Cairn needs
  `CAIRN_HARMONY_SYNC` (`host:port` of harmonyd's QUIC sync) and its
  service credential for Alight Account (`CAIRN_ALIGHT_SERVICE_KEY`).
  A push by an account with no Alight link gets an `AiReview` failed with
  "This account is not linked to an Alight Account."

## Data

- `hook_requests` (`owner, hook`): `actor`, `kind` (`review`), `review`,
  `organization`, `seat`, `subject`, `at`. Apps read it only through
  `harmony-hooks` (the account's newest 50, by `hook_requests_by_time`
  `owner, at`).
- `code_reviews.origin`: the `HookOrigin`, nil for a review the person
  asked for; `callback` and the capability are server-only and never
  answered by any query.

Migration `hook-requests` (the next id in `HarmonyMigrations.all`) adds
`code_reviews.origin` (nil for every existing row, carried across
unchanged by `TableColumnsMigration`) and the index
`code_reviews_by_change`; `hook_requests` is a new table, which
`harmony-schema-install` creates.

## Control

Every feature is controllable (AGENTS.md):

- `harmony hooks list [--account A]` and `harmony hooks show <hook>`: the
  hooks an account received and the review each started.
- `harmony hooks review <system> <repository> <change>`: asks for a hook
  review as the signed-in person (the CLI signs in with the device's Alight
  Account; it uses `harmony-review-request`, since a person needs no
  delegation).
- HSR: `HSR.serviceHooks.list()` and `HSR.serviceHooks.read(_:)`, read-only; a hook is
  called by services, not scripts.

## Performance

A hook is one point read (`hook_requests`), one bounded range read (the
running reviews of one change, by `code_reviews_by_change` `owner, system,
repository, change`) and one write. Cairn's dispatch reads only its due
outbox range and does one delegation, one session and one call per
revision. Benchmarks: `harmony-hook-benchmark` calls the hook 100,000 times
against an account with 1,000,000 `hook_requests` and 100,000
`code_reviews`, half of them repeats; Cairn's `cairn-bench hook-outbox`
enqueues and drains 100,000 revisions over an outbox with 1,000,000
finished rows. Both report p50 and p99.
