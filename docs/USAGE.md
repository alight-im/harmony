# Model usage analytics

Status: built 2026-11-30.

Harmony records every request it sends to a model provider, so the owner
can see exactly what uses a subscription's windows or an API key's money,
what for, and why. `harmony usage` (docs/CLI.md) and
`HSRHarmonyServer.usage` read the records; every request is also one
`harmony.usage: model call` line in harmonyd's journal.

## What is recorded

One `model_usage` row per request (`ModelUsageRecord`, key `owner, call`),
failed and cancelled requests included, kept ninety days:

- **Who and what for**: the account, the conversation, the reply (assistant
  message), the harness round and attempt, and the purpose: `reply` (Chat),
  `work`, `subagent`, `compaction`, `title`, `memory` (with the memory job,
  such as `mine-work` or `fold`), `proxy` (a device or agent calling a model
  through the server's `/v1/messages` or `/v1/responses`) or `other`.
- **Where**: the provider, the model id, and the model login that served it.
- **Tokens**: fresh input (neither read from nor written to the cache, the
  same for every provider: Anthropic reports it so, the others' cached
  tokens are taken out), cache reads, cache writes, output and reasoning.
- **Price**: what the request costs at the provider's API prices
  (`costMicros`, millionths of a dollar, from the price list harmonyd
  already reads). On a subscription the same tokens use its windows instead;
  the price is the common scale requests are compared on.
- **Windows**: the usage windows the provider answered with
  (`anthropic-ratelimit-unified-*`, Codex's `x-codex-*`), as percentages.
- **Shape**: message, tool and content-block counts, system characters,
  fingerprints of the tool list and the system text, and the cache lifetime
  asked for.
- **Cache diagnosis**: outcome, cause, detail and missed tokens (below).
- **Timing**: total time and time to first output.

## Attribution

The worker binds `ModelUsageAttribution.current` (purpose, job, reply) around
the work that makes requests; `ModelLoginScope.current` already names the
account and the conversation. The harness reports each request it sends,
from `streamResponse` and from compaction's summary, to its
`ModelUsageRecording` (harmonyd's `ModelUsageLedger`); it binds a fresh
`ModelCallReceipt` around each, which `ModelLoginTransport` fills in with the
login that answered, its windows and its HTTP status. The model proxy reads
the usage out of the provider's response as it streams it through and
records the request the same way.

## Cache diagnosis

Done as Claude Code does its prompt cache break detection. Each request is
compared with the last request of the same transcript (the same reply, else
the same conversation, on the same model):

- The cache **broke** when the request read under 95% of what the earlier
  request left cached (its cache reads plus writes) and at least 2,000
  tokens less. Then the outcome is `partial` (it read some) or `miss`
  (none), and `missedTokens` is what it sent again.
- A request with nothing before it is `cold` (or `hit` when it read a
  prefix shared with other transcripts); one without caching, or from a
  provider that reports no cache figures, is `uncached`.
- The cause is the first of these that holds: `loginChanged` (a provider
  keeps one cache per account), `toolsChanged` (with the tools added,
  removed and changed), `systemChanged` (with the change in characters),
  `settingsChanged` (reasoning effort, cache lifetime or breakpoints),
  `historyRewritten` (with the first message that changed), `lookbackExceeded`
  (more than the 20 content blocks Anthropic searches back from a cache
  marker came after the last one), `expired` (nothing changed and more than
  the lifetime passed), else `serverSide` (nothing changed within the
  lifetime: the provider dropped it).

Fingerprints are FNV-1a hashes of the parts' Kten encodings; the ledger keeps
each transcript's last request in memory, so the first request after a
server restart has nothing to compare with.

## Reports

`ModelUsageReport` (HarmonyCore) sums a set of rows: totals, groups by one of
`purpose`, `model`, `provider`, `login`, `conversation`, `reply`, `day`,
`hour`, `outcome` or `cause` (costliest first), cache breaks by cause (most
missed tokens first), each login's windows, and the costliest requests.

Window use is measured, not estimated: each response reports a window's use
at that moment, so the points a window moved until the next response that
reports it belong to the requests in between, shared by price (or by
tokens, for unpriced requests). A window that started over counts its new
use from zero. Every group and cause shows the window points it used, which
answers "what used my five-hour window" directly.

## Reading usage

The `harmony-model-usage` query (`ModelUsageQuery`: `since`, `until`,
`conversation`, `after`, `limit`) answers the caller's rows oldest first,
at most 2,000 a page; `after` is the last `call` of the previous page.

```
harmony usage                         # the last 24 hours by purpose
harmony usage --since 7d --by day
harmony usage --by cause              # why the cache broke
harmony usage --conversation <conv> --calls
harmony usage --since 5h --by conversation --top 20 --json
```

From a Work script on the owner's computer:

```swift
import HSRHarmonyServer
let report = try HSRHarmonyServer.usage(HSRHarmonyServer.Usage().since("7d").by("cause"))
```
