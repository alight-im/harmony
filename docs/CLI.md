# Harmony CLI, daemon and HSRHarmony

Status: agreed with the owner on 2026-11-15; being built. Built: `build`, `install`, `server …` (with
`device-logs`, from harmonyd's journal), `record`, the Data commands, Live
debugging, `wait reply`/`wait call`, `feedback send`/`feedback resolve`, and the owner's
`account` changes. Not yet: `login`, `tokens`, `account usage reset`, the
daemon (`harmony-agentd`, `daemon start`, detached waits, `wait log`/`wait
deploy`, `audit`, buffered log tails) and HSRHarmony with its gate and
grants.

`harmony` is the one command-line tool for Harmony. It replaces
`harmony-server`. It gives an agent (a Claude Code session, a Harmony Work
reply, a script) everything needed to build, deploy, inspect, debug and
drive Harmony without waiting for a person. `harmony-agentd` is its daemon:
the part that has to stay alive and hold state. `HSRHarmony` is the HSR
plugin that gives Work scripts the same abilities, through one defined,
audited door out of the sandbox.

## Goals

- **Complete.** Anything the owner does by hand to debug Harmony (read
  server logs, read rows, send a message and watch the reply, run a Work
  script, check a login's usage, deploy, restart the tunnel) is one command.
- **Autonomous.** Every command can print JSON (`--json`), every long thing
  can be waited on (`harmony wait …`), every failure says what failed with
  the real error and exits non-zero. No command prompts unless `--interactive`.
- **Safe by construction.** No command takes a shell string. Destructive and
  outward actions (deploy, restart, delete, send as the person) are named
  operations with their own permission, never a generic "run".
- **Cross-platform.** macOS and Linux first; nothing POSIX-only in the design
  (Windows stays reachable): local transport is loopback TCP, not Unix
  sockets.

## Sign-in

The CLI and daemon act for one Harmony account through an **account token**
(`HARMONY_ACCOUNT_TOKENS` on the server, already supported for service
clients), one per agent, mapped to the owner's account. `harmony login
--token <token> --name <agent name>` stores it in the config directory
(`~/.config/harmony/credentials`, file mode 0600; on Windows the user's
AppData with an owner-only ACL). Each agent's token is separate so its
writes are attributed and it can be revoked alone (`harmony tokens revoke
<name>`, owner only).

Until `harmony login` and the daemon are built, every command that acts on
the account (`get`, `rows`, `send`, `follow`, `stop`, `retry`, `replay`,
`wait`, `work run`, `record`, `tunnel status`) connects over sync itself
with a temporary replica: `--host`/`--port`/`--token`/`--trust-roots` or
`HARMONY_HOST`, `HARMONY_SYNC_PORT`, `HARMONY_ACCOUNT_TOKEN` and
`HARMONY_TLS_TRUST`. With no host and no token, it signs in as this
computer's tunnel agent, from the credentials the Mac app stores for it
(`tunnel-device.plist`, docs/DATA.md, Tunnel): the server signs that in as
the owner, so on a computer with the tunnel on an agent needs no flags. No
command prints a token or the device key.

## The daemon: `harmony-agentd`

One per computer and user, started by `harmony daemon start` (a launch agent
on macOS, a user systemd unit on Linux) and by any command that needs it.

It holds what must outlive one command:

- A **KwiftDB replica** of the account over QUIC (like the apps and the
  tunnel agent), so reads are local and live, and `watch`/`wait` are
  subscriptions, not polling.
- **Box connections** over NetBird (plain `ssh` to a peer name, never a raw
  address or Tailscale), reused across commands, each command bounded by a
  timeout. The box is `HARMONY_BOX` when set, else the `login@peer` line in
  `~/.harmony/box`; the login user needs passwordless sudo.
- **Watches and waits** an agent started (`harmony wait reply …`), so a
  command can return immediately with a wait id and an agent can collect it
  later (`harmony wait result <id>`).
- **Log tails** of the box's journal and the tunnel agent's log, buffered,
  so `harmony logs --since 5m` answers without a fresh ssh.
- The **outside-call gate** for HSRHarmony (below).
- An **audit log** of every write, deploy and outside call: who (token
  name), what, arguments, result, time. `harmony audit` reads it.

The CLI talks to the daemon over **loopback TCP** on a port in the config
directory, authenticated by a random per-daemon secret in a 0600 file. The
protocol is Kten frames: request `{id, operation, arguments}`, answers
`{id, result | error}`, and streamed `{id, event}` for watches. A command
that needs nothing persistent (`harmony build`) runs without the daemon.

## Commands

Grouped; every one takes `--json`. `<conv>` accepts an id or a title
fragment (an ambiguous fragment fails and lists the matches).

### Server and box (`harmony server …`)

| Command | Does |
| --- | --- |
| `status` | harmonyd state on the box: active, version (build revision), uptime, memory, disk, sync port reachability, open replies |
| `logs [--since] [--grep] [--follow]` | the box's harmonyd journal |
| `device-logs [--device ios\|mac] [--since] [--lines]` | the apps' log lines the server received (debug builds; harmonyd writes them to its journal under `device.<device>`) |
| `deploy [--release]` | build harmonyd for Linux, ship it, restart, wait until healthy, roll back to the previous binary when it is not |
| `restart` / `stop` / `start` | harmonyd on the box, waiting for active replies unless `--now` |
| `env list` / `env set NAME` / `env unset NAME` | `/etc/harmony/harmonyd.env`; values are read from stdin, never echoed, never logged |
| `rollback` | the previous binary |
| `health` | `status` plus a sign-in and a no-op query through sync, timed |

### Apps (`harmony app …`)

| Command | Does |
| --- | --- |
| `publish <file.hsr> [--built-in] [--section popular\|new] [--publisher <id>]` | the operator publishes an App's `.hsr` (its details, functions, groups and skill read from it here) as a publisher the signed-in account is a member of (its only one without `--publisher`); harmonyd refuses it otherwise. `--built-in` gives it to every account |
| `unpublish <app>` | stops publishing it: harmonyd drops it from the catalog and from every account given it built in |
| `built-in <app> on\|off` | makes a published App built in (every account gets it) or not, without uploading it again; made ordinary, it leaves every account that only had it built in, and stays with anyone who installed it |
| `add <app>` | adds a catalog App to the signed-in account, enabled (`harmony-app-add`): its computers install it |
| `enable <app>` / `disable <app>` | enables or disables one of the account's Apps (`harmony-app-enable`) |
| `current <app> <version>` | makes a kept version current (`harmony-app-current`) |
| `remove <app>` | removes it from the account (`harmony-app-remove`) |
| `tools [<app>]` | lists the executables the account's enabled Apps (or one) need on its computers, each computer's last report as `installed`, `missing` or `unreported` (PLUGIN_ARCHITECTURE.md, Required host tools) |

`harmony publisher members <publisher> [--add <account>]… [--remove
<account>]… [--add-me]` changes the accounts that may publish as a
publisher (docs/DATA.md, Publishers).

An App is packaged from its folder (`hsr-package <App folder>`,
PLUGIN_ARCHITECTURE.md, Writing App.klist), which also extracts its script
interface; `Plugins/Kit/scripts/build-harmony-apps.sh` packages Harmony's
own, and `HARMONY_APPS_FROM=<folder>` repackages existing `.hsr` files
without rebuilding their modules.

### Internal maker App

The private **Harmony Server** App (`harmony-server`) exposes the `harmony
build` and `harmony server …` commands through named `HSRHarmonyServer` tools.
It is a separate maintainer tool, not the public `HSRHarmony` access gate. The
App is excluded from the default/public App bundle and is packaged only when a
maker explicitly requests `harmony-server`. It is published without
`--built-in`, so no account gets it on its own, and added to the owner's
account alone with `harmony app add harmony-server`; scripts on the owner's
computers then `import HSRHarmonyServer`.

### Builds (`harmony build …`, `harmony install …`)

`build server|mac|ios|catalyst|all` and `install mac|ios`: today's
`harmony-server build/deploy`, plus the iPhone IPA (`--ipa`): **unsigned**, copied
to iCloud Drive under a unique name every time — never overwritten, never
reusing a name. Apps build debug, the server release.

### Data (`harmony get …`, `harmony list …`)

Read-only, from the replica (`harmony list …` is the same command):
`conversations [--kind] [--limit]`, `conversation <conv> [--last n]
[--all-branches]` (messages in order with their text, thinking, every tool
call's input, output and error, and failures; the active branch unless
`--all-branches`), `messages <conv>`, `models`, `logins` (no tokens),
`account` (plan, entitlements, windows, spend), `tunnel devices`, `tunnel
calls [--device] [--conversation]` (the calls not done, or a
conversation's script calls with their scripts and outputs), `memory`,
`search <words>`, `artifacts [--content]`, `pages`, `preferences`,
`feedback [<report>] [--last n | --all] [--before <report>] [--unresolved] [--screenshots <dir>]`.

`harmony project pin <project>` and `unpin` pin a project (by id or exact
title) to the top of the apps' Projects list, or unpin it
(`projects.pinned`).

`harmony avatar set <image>` stores a picture file (any format the apps
decode, such as JPEG, PNG or HEIC) in the account's file store over HTTP,
like the apps (docs/DATA.md, Moving bytes), and makes it the account's
picture (`preferences.avatar`); `harmony avatar remove` goes back to the
initials. `harmony get preferences` shows the picture's file id.

`harmony memory page show <page>` prints one memory page whole (title,
summary, content; `harmony get memory` lists them), `harmony memory page
save <page> [--file <md>]` replaces its content with a file's or standard
input's Markdown as a person's edit in the apps (`harmony-memory-page-save`,
a `memory_history` entry "Edited by hand"), and `harmony memory page delete
<page>` deletes it (`harmony-memory-page-delete`). A page is named by its id
or, for `show` and `save`, the start of one.

`harmony get feedback` reads the caller's own reports
(`harmony-feedback-reports`, `FeedbackReportsQuery`), newest first, 20 at
a time: one by id, the newest `--last n`, the next page with `--before`
the last id shown (the listing ends with `more: --before <id>` while there
are more), or `--unresolved` only. The server pages them, so a long list
is never read whole. Each shows id, time, kind, severity,
screen, app, device, text, screenshot key and whether it is resolved (with
the note). `--screenshots <dir>` downloads each listed report's screenshot
from the file store, over HTTP like the apps (docs/DATA.md, Moving bytes),
as `<report>.jpg`, then `<report>-2.jpg` and so on for a report with
several. `harmony feedback send "text" [--kind bug|idea] [--image <jpeg>]…
[--screen …] [--conversation …] [--severity 1-4]` sends a report the way
the apps do, with any number of JPEG images. `harmony feedback resolve <report> --note "…"` marks
one resolved (`harmony-feedback-resolve`, a row in `feedback_resolutions`).
`harmony publisher rename <publisher> <name>` renames an App publisher on
every App it publishes (`harmony-publisher-rename`, docs/DATA.md,
Publishers).
Reports are owner-scoped like every row, and the data has no operator
identity that could read another account's. The server operator reads
every account's with `harmony get feedback --every-account [--since]`, from the `harmony.feedback` lines harmonyd writes to its journal
(text cut at 500 characters), over the box connection like `harmony server
logs`; nothing reads harmonyd's store from a shell.

`harmony rows <table> [--where col=value …]` reads up to 500 raw rows of
one of the caller's own tables (`harmony-rows`: tables with an `owner`
column, only the caller's rows; a condition's value is read as the
column's type). Secret columns are never answered: `model_logins`'
`access`, `refresh` and `idToken`, `model_login_requests`' `verifier`,
`oauthState`, `nonce`, `code` and `returnedState`, `tunnel_devices`'
`keyHash`.

`harmony usage [--since 24h] [--until …] [--by purpose|model|provider|login|conversation|reply|day|hour|outcome|cause]
[--conversation <conv>] [--purpose <purpose>] [--top 10] [--calls]` reports
what the account's model requests cost, what they were for, the
subscription window points they used, and why the prompt cache broke
(docs/USAGE.md); `--calls` lists the requests. `HSRHarmonyServer.usage`
runs it from a Work script.

### Hooks (`harmony hooks …`)

The public hooks other Alight services called for the account (HOOKS.md):

- `harmony hooks list`: the newest 50, newest first: key, time, caller,
  kind, organization and seat, and the review each started.
- `harmony hooks show <hook>`: one hook and its review's state, failure or
  decision.
- `harmony hooks review <system> <repository> <change>`: asks for a review
  as the signed-in person, like the hook does for a service.

### Live debugging

| Command | Does |
| --- | --- |
| `harmony send <conv|--new> "text" [--model] [--thinking] [--work <folder> [--device]] [--title] [--no-wait]` | sends as the account and prints the reply as it streams: text, thinking, each tool call with its input and output; exits when the reply ends, non-zero when it failed |
| `harmony follow <conv>` | streams whatever happens in a conversation from now on, until interrupted |
| `harmony stop <conv>` | stops the running reply |
| `harmony steer <conv> "text" [--next-step]` | sends a message into a running reply, interrupting a waiting script by default; `--next-step` waits instead |
| `harmony retry <conv> [--message] [--model]` | answers a user message again (the active branch's last without `--message`; a reply's id retries its user message) and prints the reply as it streams |
| `harmony replay <conv> --message <id> [--model]` | re-sends the same input to a new conversation of the same kind, Work folder, computer, model and effort, to reproduce a failure |
| `harmony work run [--device <d>] --folder <f> --script <file|->` | runs a Swift script through that computer's tunnel like a Work reply's `run_script` (`harmony-tunnel-script-run`, a call with no conversation), prints its output |
| `harmony work jobs <conv> [--running]` | lists the conversation's script and monitor jobs |
| `harmony work stop <job>` | stops a running script or monitor job |
| `harmony work auto-sync [on|off]` | shows or changes the account's automatic Work folder sync preference |
| `harmony tunnel status` | the local tunnel agent: running (launchd's view), version (its app bundle), last heartbeat (the device's `seen`), calls in flight, compiler cache state (HSR's cache folder: size, files, last write) |
| `harmony tunnel restart` | restarts the local tunnel agent (`launchctl kickstart -k`; macOS only so far) |

### Waiting and autonomy

`harmony wait reply <conv>`, `wait call <id>`, `wait log --grep <pattern>
[--on box|tunnel]`, `wait deploy`, each with `--timeout` (default 10 min,
max 1 h) and `--detach` (returns a wait id; `harmony wait result <id>`
collects it). Exit codes: 0 done, 1 failed (with the reason), 2 timed out,
3 not signed in or not allowed.

Built so far, without the daemon: `wait reply <conv>` (until the
conversation is idle; prints its newest message) and `wait call <id>` (until
the tunnel call is done or cancelled; prints it), each with `--timeout`.
`--detach`, `wait result`, `wait log` and `wait deploy` need the daemon.

### Context export

`harmony record start` and `harmony record stop` begin and end the account's
context export sessions (docs/DATA.md, Context export); `start` prints the
session's id. They connect over sync like the apps, with `--host`/`--port`/
`--token` or `HARMONY_HOST`, `HARMONY_SYNC_PORT` and `HARMONY_ACCOUNT_TOKEN`,
and need no daemon.

### Accounts (owner only)

`harmony account plan <id>`, `account entitlement <name> plan|on|off`,
`account enforce on|off`, `account usage reset`, `tokens list|create|revoke`.

Built so far: `account plan`, `account entitlement` and `account enforce`
(the mutations the apps' owner settings use). `account usage reset` and
`tokens` wait for their server mutations (What changes elsewhere).

## HSRHarmony and calls outside the sandbox

Work scripts run in WebAssembly with only their folder. HSRHarmony gives them
the CLI's abilities without giving them a shell, through one door: the
**outside-call gate** in `harmony-agentd`.

### How a call travels

1. A script calls a typed function, for example
   `try HSRHarmony.serverLogs(since: .minutes(5), grep: "reply failed")`.
2. The HSR host (the tunnel agent) sees the `HSRHarmony` plugin and, instead
   of handling it in-process, forwards `{operation, arguments, call,
   conversation, device}` to the local daemon over its loopback port,
   authenticated with the daemon secret (the tunnel agent runs as the same
   user, so it can read the 0600 file; a script cannot: it has no file
   access outside its folder and no network).
3. The gate checks the operation against the **operation catalog** and the
   person's **grants**, runs it, writes the audit entry, and answers a
   bounded result (at most 256 KiB; longer output is cut, its end kept, with
   a note).

### The operation catalog

Every outside operation is declared once, in Swift, with: its name
(`server.logs`), typed arguments, its **class**, and its doc comment (which
`HSR.searchTools` serves like any other function). No operation takes a
command string, a path outside the Work folder, or a URL.

| Class | Examples | Default |
| --- | --- | --- |
| `read` | server status/logs, device logs, rows, conversations, account, tunnel status | allowed |
| `debug` | send/follow/replay in a **new** conversation, work run in the same folder | allowed |
| `write` | send into an existing conversation, retry, stop, preferences, memory edits | needs a grant |
| `operate` | build, install, deploy, restart, rollback, tunnel restart, env set | needs a grant, and each run is shown in the app with a stop button |
| `owner` | plan, entitlements, tokens | needs a grant; never from a temporary conversation |

### Why this is the only door

A script is WebAssembly with no network, no processes and only its Work
folder; its one way out is the host import `hsr.call` (a typed request in,
a bounded answer back). HSRSwift, HSRCargo and HSRCairn already use it; the
tunnel agent runs them with argument arrays it builds itself. HSRHarmony uses
the same import, but the tunnel agent does not run it: it forwards it to
`harmony-agentd`, a separate process (decided by the owner), adding the
conversation, Work folder and computer itself, so a script cannot claim to be
another conversation or folder. The threat the gate is built for is a model
steered by what it read (a file, a web page, a log): every operation is a
power such a model has, so the checks live outside the script and the model.

Harmony's own secrets stay out of reach of HSR file access whatever the Work
folder is: `HSR.files` refuses the Harmony config and data directories
(`~/.config/harmony`, `~/Library/Application Support/Harmony`, and the
Windows and Linux equivalents), so a Work folder of the home directory cannot
read the daemon secret, the account token or the tunnel's device key.

### Grants

The person grants classes per Work folder in Settings > Work > (folder) >
Harmony access: `write`, `operate`, `owner`, each off by default, each with
an optional expiry. Grants are rows in KwiftDB (`hsr_grants`: owner, folder,
class, expires, created), so the daemon reads them from its replica and the
person can revoke them from any device. A granted class runs without asking
each time (the owner's decision: autonomy over per-call approval); the app
shows every outside call of a reply in its tool calls, and the audit log
keeps them. A refused call fails with "This Work
folder isn't allowed to <operation> (needs <class> access; grant it in
Settings > Work)." The model reads that and can tell the person.

### Limits

- One outside call at a time per script; each with a timeout (default 60 s,
  `operate` 30 min).
- At most 20 `write` and 5 `operate` calls per reply.
- Cancelling the reply cancels the call; the gate kills what it started.
- Env values, tokens and login secrets never reach a script or the audit log.

## What changes elsewhere

- `harmony-server` is removed; AGENTS.md's "harmony-server" section becomes
  "harmony" with the same rules (never stop/restart harmonyd in the
  foreground from inside a run).
- `docs/PLUGIN_ARCHITECTURE.md` gains HSRHarmony under Built-in plugins and
  the gate under Isolation.
- `docs/DATA.md` gains `hsr_grants`, the account-token names in sign-in, and
  the queries/mutations the CLI needs that the apps do not have yet (owner
  usage reset, token management).
- `MAP.md` and `CODE_MAP.md` list `Tools/Sources/harmony` and
  `harmony-agentd`.

## Decisions

1. `debug`-class `send` into a new conversation is allowed by default. By
   rule (stated in HSRHarmony's skill and the CLI's help, not enforced),
   an agent sends on GPT 6 Luna (`openAI/gpt-6-luna`) unless the person
   asked for another model.
2. `operate` grants apply to a Work folder on any of the person's
   computers; the call runs on the daemon of the computer the folder is on.
3. `server.env.set` and `server.env.unset` are `operate`-class operations
   reachable through a grant. The value travels only from the script to the
   daemon to the box's env file; it is never printed, answered or written to
   the audit log (the audit records the name only).
