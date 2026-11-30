# Code review

Status: specified on 2026-11-28 from the owner's request; built as described
below except where a section says "Planned".

Harmony reviews code changes: a change request in a version control system
(a Cairn changeset request, a GitHub pull request, a branch of a plain git
repository) is read by one to five reviewer models, each on its own; one
more model then reads every review, keeps what holds up and decides
whether the change is approved or needs changes; and the result goes back
to the version control system, where it shows as files reviewed, comments
on lines and the approval or the requested changes.

Harmony owns review the way it owns pages (PAGES.md): its own model of
changes and reviews, the pipeline, the settings, the sessions and the
records. Version control systems reach it through **adapters**, which are
Apps' HSR plugins (PLUGIN_ARCHITECTURE.md). An adapter only translates
between its system and Harmony's model; it never decides anything, and
Apps never talk to each other: when an App wants a review it asks Harmony.

## Harmony's model of a change

| Type | Is |
| --- | --- |
| `VersionControlSystem` | One registered system: `system` (its id, such as `cairn`, `github`, `git`), `name`, and the App whose plugin adapts it |
| `ChangeReference` | Which change, as its system names it: `system`, `repository` (`tessera`, `owner/name`, a path), `change` (`512`, a pull request number, a branch) |
| `ChangeSnapshot` | One revision of a change, whole: its reference, `revision` (`3`, a commit), `title`, `description`, `author`, `base` (what it applies to), `url` (where a person opens it; nil for none) and `files` |
| `ChangedFile` | `path`, `status` (`added`, `modified`, `deleted`, `renamed` with `previousPath`), `patch` (unified diff hunks, nil for binary files) |
| `ReviewFinding` | One thing a reviewer found: `path` and `line` (the line in the new file; both nil for the change as a whole, `line` nil for a whole file), `severity` (`blocking` or `advice`), `text` (Markdown) |
| `ReviewVerdict` | `approve` or `requestChanges` |
| `ReviewerReport` | One reviewer's review: its model, its session, its verdict, `summary`, findings; or why it has none |
| `ReviewDecision` | The judged result: verdict, `summary`, the findings kept, and `reviewedFiles`: every changed file with no blocking finding |
| `ReviewPublication` | What the adapter did with a decision: `published` (with `url` and a one-line `note`) or `superseded` (the change moved to a newer revision before it could be published) |

A snapshot holds at most 4 MiB of patch text and 2,000 files; a larger
change is refused when it is requested ("The change is too large to review:
…"), so a review never starts on a change it cannot show. Paths are
relative, `/`-separated, never absolute and never with `..`.

**The decision's rules** (Harmony applies them, not the model):

- the verdict is `requestChanges` exactly when at least one blocking finding
  is kept, `approve` otherwise, whatever the judge wrote;
- `reviewedFiles` is every changed file no blocking finding names; a blocking
  finding on the change as a whole (no `path`) leaves no file reviewed;
- a finding whose `path` is not a changed file is moved to the change as a
  whole, its text prefixed with the path it named; a `line` past the file's
  end, or on a deleted file, is dropped and the finding names the whole file.

## Adapters

An App declares in its `.hsr` that its HSR plugin is the adapter of one
system (`versionControl`: `system` and `name`; `hsr-package
--version-control cairn:Cairn`). The server reads it with the rest of the
App's details when the App is published (`AppDetails.versionControl`), so
the systems an account can review are the Apps it has enabled that declare
one. Two Apps declaring the same system: the built-in one wins, then the
one published first.

The adapter's plugin answers two operations, which Harmony calls as host
calls (PLUGIN_ARCHITECTURE.md, Calls on another machine) on the computer
that holds the review's Work folder, in that folder:

| Operation | Request | Answers |
| --- | --- | --- |
| `vcs.snapshot` | `ChangeReference` | The change's latest revision as a `ChangeSnapshot` |
| `vcs.publish` | `ReviewPublishing`: the reference, the reviewed `revision`, the `ReviewDecision`, the review's id and its sessions' titles | `ReviewPublication` |

Both are JSON in the HSR ABI, as every HSR call is; the HSR SDK holds the
same types (`HSRChangeSnapshot`, `HSRReviewDecision`, …) and
`HSRVersionControlPlugin.run(_:)` dispatches the two operations to a type
that adopts `HSRVersionControlAdapter`:

```swift
struct CairnAdapter: HSRVersionControlAdapter {
  func snapshot(of change: HSRChangeReference) throws -> HSRChangeSnapshot
  func publish(_ publishing: HSRReviewPublishing) throws -> HSRReviewPublication
}
```

`vcs.publish` must be safe to run twice for one review (a retry after a
lost answer): an adapter keeps, in its App data (`HSR.appData`, key
`review-published/<review id>`), how many of its writes for that review are
done, and a retry goes on from there. The adapters' logic is the HSR
package's `HSRVersionControlAdapters` library (tested against recorded
command output); the Apps' plugins (`CairnHSR`, `GitHubHSR`, `GitHSR` in the
Kit) wire it to the host's `process.run`. The host keeps at most 1 MiB of a
command's output, so a change whose `--json` answer is larger is refused as
too large to review.

### Cairn

The Cairn App (`cairn`) adapts Cairn with the `cairn` command line, signed
in on that computer:

- **Snapshot**: `cairn review <repo> <id> --json`: the request's title,
  description, author, latest revision and, per file, its operation and
  patch (`diff.files`).
- **Publish**: first `cairn review --json` again; when the request has a
  newer revision than the one reviewed, nothing is written and the answer is
  `superseded`. Otherwise:
  - each finding with a `path` and `line` becomes a line comment
    (`cairn comment <repo> <id> <text> --path P --line N`, on the new side);
    a finding on a whole file comments on the file's first line;
  - one comment on the request carries the decision: verdict, summary,
    findings on the change as a whole, and the review's sessions;
  - `reviewedFiles` are approved (`cairn approve <repo> <id> --path …`), so
    Cairn shows them reviewed; with an `approve` verdict that is every file,
    which approves the request, and Cairn queues it to land like any
    approved request.
  - Each comment starts with `Harmony review <first 8 characters of the
    review id>`.

  Cairn records the comments and approvals as the account the computer's
  `cairn` is signed in as (Accounts, below). Cairn has no "changes
  requested" state of its own yet: a request with requested changes is one
  whose files are not all approved, with the decision comment saying why.

### GitHub

The GitHub App (`github`) adapts GitHub pull requests with the `gh` command
line signed in on that computer. `repository` is `owner/name`, `change` the
pull request's number.

- **Snapshot**: `gh pr view <n> --repo <r> --json
  number,title,body,author,headRefOid,baseRefName,url,files` and `gh pr diff
  <n> --repo <r>`, split per file.
- **Publish**: when the pull request's head is not the reviewed commit, the
  answer is `superseded`. Otherwise one pull request review
  (`gh api repos/<r>/pulls/<n>/reviews`, `commit_id` the reviewed commit,
  event `APPROVE` or `REQUEST_CHANGES`, the decision as its body, each
  finding on a line the diff shows as a comment on the `RIGHT` side; GitHub
  takes comments only there, so the others go in the body), then each
  reviewed file is marked viewed (GraphQL `markFileAsViewed`). GitHub refuses `APPROVE` and `REQUEST_CHANGES` on one's own pull
  request; the review then goes as `COMMENT` and the note says so.

### Git

The Git App (`git`) adapts a plain git repository in the Work folder, with
`git`. `repository` is the repository's folder inside the Work folder (`.`
for the folder itself), `change` a branch; the base is `origin/HEAD`, else
`main`.

- **Snapshot**: the branch's head commit as `revision`, its subject and body,
  its author, `git diff <merge-base>..<branch>` per file.
- **Publish**: when the branch's head moved, `superseded`. Otherwise the
  decision is written as a git note on the reviewed commit in
  `refs/notes/harmony-review` (`git notes --ref harmony-review add -f`):
  verdict, summary, the reviewed files and every finding as
  `path:line: severity: text`. Git has no review server; the note is the
  record, and `git notes --ref harmony-review show <commit>` reads it.

## Requesting a review

`harmony-review-request` (`review`: a new id, the `ChangeReference`, `at`)
records a review for the caller. Anyone acting for the account can call it:

- a Work script: `HSR.reviews.request(system:repository:change:)` answers
  the review's id; `HSR.reviews.read(_:)` answers its state and, once
  decided, its decision; `HSR.reviews.list()` the account's newest 50;
- the apps (a "Review a change" action is Planned).

It is refused when the account's review settings have no Work folder, when
no enabled App adapts the system, and when a review of the same change is
already running (it answers that review's id instead). A finished review
does not block another: asking again reviews the change's latest revision
afresh.

**Automatic reviews from Cairn** go through the review hook (HOOKS.md):
Cairn calls `harmony-hook-review` on every pushed revision, as the person
who pushed, through their organization seat. **Planned:** an adapter's
plugin watching a system that cannot call hooks (`HSR.runs.schedule`, every
5 minutes) and requesting a review for every new revision of the requests
the person chose.

## Settings

Settings → **Code Review**:

- **Reviewers**: one to five rows, each a model (any the account's model
  picker offers) and its effort; **Add reviewer** under the list while
  there are fewer than five, and each row removable while there are more
  than one. The same model may appear more than once: each row is its own
  independent review.
- **Final review**: the model that reads every review and decides, with its
  effort.
- **Work folder**: where review sessions run, from the account's Work
  folders. The adapter's command line (`cairn`, `gh`, `git`) must be signed
  in on that folder's computer.
- **Version control**: the systems the account can review (the enabled Apps
  that adapt one), each with its App; read only.

Stored in `review_settings` (Data). Until the person saves them, reviews
use their home model once as the reviewer and once as the final review, and
cannot start without a Work folder.

## The pipeline

A review's `state` moves forward only:

`requested` → `reviewing` → `judging` → `publishing` → `published`, or
`failed` from any state but `published`. Each step is a worker mutation
that re-checks the state on the leader, so instances never do a step twice
(Worker, Code reviews).

1. **Snapshot** (`requested`). The worker calls the adapter's
   `vcs.snapshot` on the Work folder's computer. With the computer offline
   the review waits (`waiting` says so) and goes on when the computer is
   back. A failed call is retried like a publish (step 4).
2. **Independent reviews** (`reviewing`). One Work session per reviewer,
   all started at once, each in the review's Work folder with its model and
   effort. Each gets the same first message, the `review.reviewer` prompt
   (`Resources/ReviewPrompts.md`) with the change: its header, description
   and patches (at most 300,000 characters of patches; the files past that
   are listed, and the reviewer reads them with its Work tools). The
   reviewer works like any Work reply (it can read the folder, build, run
   tests) and ends its answer with its review in the review XML form below.
   Reviewers never see each other's work.
3. **Final review** (`judging`). Once every reviewer session is idle, the
   worker reads each one's last answer. A reviewer that failed, was stopped
   or wrote no readable review is left out, and the final review is told
   which and why; with none left the review fails. One more Work session,
   the final review, gets the `review.judge` prompt: the same change, every
   kept review in full (verdict, summary, findings, by reviewer number), and
   the job: check each finding against the code, drop false positives and
   anything not caused by this change, merge duplicates, keep severities
   honest, and answer one review in the same form. An unreadable final
   answer is sent back to that session once, with the error, as its next
   message; a second unreadable answer fails the review.
4. **Publishing** (`publishing`). Harmony applies the decision's rules and
   calls the adapter's `vcs.publish` on the folder's computer. A failed call
   is retried after 30 seconds, 2, 8 and 32 minutes; after the fifth attempt
   the review fails with the adapter's error. `superseded` ends the review
   `published` with that outcome; nothing was written to the system.

Stopping any session of a running review (the stop button, or deleting the
session) fails the review: "Stopped by the person in <session>." A review
fails after 6 hours from its request whatever it is waiting on.

### The review XML form

Every reviewer, and the final review, ends its answer with exactly one
element:

```xml
<review verdict="request-changes">
  <summary>The cache never expires entries written before the restart.</summary>
  <finding path="Sources/Cache/Store.swift" line="88" severity="blocking">`expiry` is read before it is loaded, so every old entry lives forever. Load it first.</finding>
  <finding path="Sources/Cache/Store.swift" severity="advice">The file holds three types; split them.</finding>
  <finding severity="advice">The change has no test for the restart path.</finding>
</review>
```

- `verdict` is `approve` or `request-changes`; `summary` one or a few
  sentences; any number of `finding`s, each with `severity` `blocking` or
  `advice`, optional `path` and `line` (a positive integer, the line in the
  new file), and its text as the element's content (Markdown).
- Harmony reads the last `<review` … `</review>` in the answer with the page
  XML reader's rules (PAGES.md, The XML form): an unknown element or
  attribute, a malformed document, a `line` without `path`, or a second
  `summary` is an unreadable review, with the line and column.

## Review sessions

Every reviewer and every final review is a real Work conversation in the
person's account: `kind` `work`, in the review's Work folder, titled
`Review <n>/<count>: <change title> (<model>)` or `Final review: <change
title>`, and marked with `review` (the review's id). They are ordinary Work
conversations in every other way: their full history, tool calls and
scripts can be opened and read, and the person can write to one after it
ended.

- **Work lists them under a flag.** The Work list hides conversations with a
  `review` by default. Its filter menu's Types submenu has **Reviews**; on,
  they list with the rest, each marked "Review". The choice is kept on the
  device (DATA.md, The Work list).
- **From a review to its sessions, and back.** The review row lists its
  sessions (conversation, role, reviewer number, model); a session's
  `review` names its review. A review session's header shows the change
  (system, repository, change, revision) and its review's state.

## Accounts

Reviews run in, and land in, the Harmony account that asked for them: its
settings, its models and logins, its Work folder, its sessions and its
`code_reviews` rows. A person signs in to Harmony with their Alight Account
(DATA.md, Rules, Sign-in): the Alight sign-in (the Cognito `sub`) is linked
once to one Harmony account in `account_identities`.

What a review writes to the version control system is written by the
adapter's command line on the person's own computer, so it is signed by the
account that command line is signed in as there (their Cairn account, their
GitHub account). That is the link that carries reviews today, and it never
leaves the person's computer: Harmony holds no Cairn or GitHub credential.

**State of the Alight link** (2026-11-28): Harmony signs in with Alight
Accounts. Cairn does not yet: its accounts sign in with GitHub or a token
(Cairn DESIGN.md), and nothing in Cairn knows an Alight Account. The plan,
for Cairn's side, in this order:

1. Cairn verifies Alight access tokens as Harmony does (same pool, its own
   app client id) and keeps an `(issuer, subject) → account` link, written
   once, with an operator list for existing accounts like
   `HARMONY_ACCOUNT_LINKS`.
2. Cairn's pushes are reviewed in the pusher's own Harmony account, with
   their own settings: Cairn calls the review hook with an Alight
   delegation token naming the pusher's subject and seat, and Harmony
   resolves the subject through `account_identities` (HOOKS.md). The
   decision returns to Cairn through the hook's callback, not the
   adapter.

## Gating landing

Planned, and not built now: the self-approval process of AGENTS.md stays
as it is until the owner switches it.

The review hook (HOOKS.md) makes every pushed revision get a Harmony
review and records the decision under `agent:harmony-review`. The gate is
the step after it, per repository: every
revision gets a Harmony review, and a changeset lands only when Harmony has
approved that same revision. With this pipeline that becomes: Cairn asks
Harmony for a review of each new revision (for the pusher's linked Harmony
account, Accounts above), Harmony's decision is recorded on that revision
under Cairn's synthetic `agent:harmony-review` reviewer instead of the
person's account, and a newer push supersedes the running review. Nothing in
the pipeline changes; only where the request comes from and whose name the
adapter writes under.

## Data

- `review_settings` (`owner`): `reviewers` (one to five `ReviewerChoice`:
  `model`, `thinking`), `judge` (a `ReviewerChoice`), `folder` (a Work
  folder id; nil until chosen), `updated`.
- `code_reviews` (`owner, review`): `system`, `repository`, `change`,
  `revision` (nil until the snapshot), `title`, `url`, `snapshot` (the
  `ChangeSnapshot`), `folder`, `reviewers`, `judge` (the settings it
  started with), `state`, `sessions` (`ReviewSession`: `conversation`,
  `role` `reviewer` or `judge`, `number`, `model`), `reports`
  (`ReviewerReport`s), `decision`, `publication`, `attempts` and `due` (of
  the step being retried), `call` (the adapter call out), `waiting` (why it
  waits; nil when it does not), `failure`, `created`, `updated`.
- `conversations.review`: the review a session belongs to; nil for every
  other conversation.

DATA.md lists the functions; migration 7 (`code-review-sessions`) gives
`conversations` its `review` column.
