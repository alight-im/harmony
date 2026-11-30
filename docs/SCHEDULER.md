# Scheduler

Status: agreed with the owner on 2026-11-27.

Harmony has one durable scheduler, and it is infrastructure: nothing a
person sees is a "scheduled task" (BOTS.md, Scheduling). It runs:

- **hook runs**: the notifications a hook sends (PLUGIN_ARCHITECTURE.md,
  Hooks);
- **delayed plugin runs**: a plugin asking to be run again later, such as
  in 5 minutes (PLUGIN_ARCHITECTURE.md, Delayed runs);
- later, **bot timers**: relative or recurring wake-ups of an Agent Bot
  (BOTS.md). Bots are not built yet; the records below already carry a run
  target and a recurring schedule so a bot is one more target, not a new
  scheduler.

Everything is KwiftDB rows (docs/DATA.md, `timers` and `scheduled_runs`), so
nothing is lost when the server restarts or every computer is off. A
plugin's payload is opaque bytes (its own Kten, typically); nothing of the
scheduler is JSON.

### Agent Bot wake queue

The worker can persist a pending Agent Bot wake in `bot_wakes`, separate
from `scheduled_runs`. The key is `(owner, bot, timer, due)`, where `due`
is the scheduled occurrence, not the attempt time. Re-enqueueing the same
occurrence preserves the first row and its `created` timestamp. New wakes
require an enabled Agent Bot under that owner.

This is enqueue infrastructure only. There is no wake receiver yet, so
Bot timer creation and firing are not enabled.

## Timers

A timer is something that fires later, once or on a schedule. A delayed
plugin run is a timer that fires once.

| Field | Meaning |
| --- | --- |
| `timer` | Its id (lowercase UUID text, made by the creator) |
| `target` | What it runs: `plugin` (later also `bot`) |
| `app`, `operation`, `payload` | `plugin`: the App, the operation of its HSR plugin, and the App's own bytes (at most 64 KiB) |
| `schedule` | When it fires, below |
| `state` | `active`, or `finished` once a `once` timer has fired |
| `nextRun` | When it fires next, in milliseconds since 1970; 0 when `finished` |
| `createdBy` | The App whose plugin created it |
| `created`, `updated` | Milliseconds since 1970 |

### Schedules

A schedule is one of:

| `kind` | Fields | Fires |
| --- | --- | --- |
| `once` | `at` | Once, at `at` (milliseconds since 1970) |
| `interval` | `every` (minutes, 5 to 44,640), `start` | At `start`, then every `every` minutes after it |
| `daily` | `hour`, `minute` | Every day at that wall-clock time |
| `weekly` | `weekdays` (1 = Monday … 7 = Sunday, at least one), `hour`, `minute` | On those days at that time |

and a `timeZone` (an IANA identifier such as `Europe/Paris`). `daily` and
`weekly` follow the time zone's clock: across a daylight-saving change a
timer keeps its wall-clock time, a time that does not exist that day fires
at the first minute after the gap, and a time that happens twice fires at
the first. New kinds are new `kind` values with their own fields.

The **next run** is the first time the schedule names strictly after the
time it is computed from (for a new timer, one millisecond before it was
made, so a delay of 0 fires at once). **Missed times are not replayed**:
when the server was down past several of a timer's times it fires once, as
soon as it can, and its next run is the first time after now. While a
timer's last run has not ended, its next times add no run: each is logged as
skipped, so a recurring timer never piles up runs.

Plugins create only `once` timers of their own App, through delayed runs.
The other kinds are for bot timers.

## Runs

A run is a `scheduled_runs` row: one thing to deliver now.

| Field | Meaning |
| --- | --- |
| `run` | Its id: `<timer>-<time>` for a timer's run, so firing twice adds one run |
| `timer` | The timer; nil for a hook run |
| `kind` | `plugin` (a timer's) or `hook` (later also `bot`) |
| `app`, `operation` | The App and the operation of its HSR plugin |
| `payload` | A timer's payload |
| `hook`, `event`, `page`, `version`, `change` | A hook run's notification fields |
| `due` | When it may be sent |
| `state` | `queued`, `sent` (the call is out), `done`, `failed` |
| `attempts` | How many times it was sent |
| `device`, `call` | The computer and tunnel call of the attempt out |
| `error` | The last attempt's failure |
| `ended` | When it ended; nil before |
| `created`, `updated` | Milliseconds since 1970 |

Delivery (where, order, retries, failures) is PLUGIN_ARCHITECTURE.md,
Delivery. A `done` run is deleted 24 hours after it ended, a `failed` one
after 7 days; a `finished` timer is deleted with its last run.

## Functions

| Name | Kind | Does |
| --- | --- | --- |
| `harmony-timers` | query, `app` | The App's timers, by `nextRun` |
| `harmony-plugin-run-schedule` | mutation | A delayed plugin run: adds a `once` timer for the calling App (`timer`, `app`, `operation`, `delay` in milliseconds from 0 to 30 days, `payload`, `at`); refused past 1,000 active timers of that App |
| `harmony-plugin-run-cancel` | mutation | Deletes one of the App's active timers that has not fired; answers whether it did |
| `harmony-timer-fire` | server | Fires a due timer: adds its run (or logs a skipped time), advances `nextRun`, finishes a `once` timer |
| `harmony-plugin-run-send` | server | Sends a due `queued` run to a computer (PLUGIN_ARCHITECTURE.md, Delivery) |
| `harmony-plugin-run-settle` | server | Ends a `sent` run's attempt: `done`, back to `queued` at its retry time, or `failed` |
| `harmony-scheduled-runs-prune` | server | Deletes runs and finished timers past their age |

The worker's `PluginRunDispatcher` looks at `timers` by `nextRun` and at
`scheduled_runs` by `due` every 5 seconds, on every instance; its writes
are the server mutations above, which re-check on the leader, so two
instances never send one attempt twice.
