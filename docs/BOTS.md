# Bots

Bots are a top-level concept in Harmony, separate from Chat. A chat is a
conversation the person drives; a bot is work that keeps going without
them: on a schedule, on events, or for as long as a large job takes.

## When to use what

- **Chat** is for one-off or small tasks: rewrite a CV, add a feature once.
  Chat and Work are merging: every chat picks where it runs. By default that
  is a new folder for the chat, on the last-selected tunnel or the cloud.
- **An Agent Bot** is for anything recurring or frequent (check email
  hourly) or large (rewrite a codebase). A person can have any number of
  them.
- **The Chat Bot** is exactly one per person: a conversational bot over
  iMessage, in the style of Poke. It sends a daily brief, talks with the
  person and hands work to Agent Bots. It never runs a long task itself, so
  it is always free to reply. A Chat Bot that took on a long task would be
  "reserved" and would stop being a chat, so it delegates instead.

## Scheduling

Harmony has one durable scheduler, and it is infrastructure: it fires bot
timers, delayed plugin runs and hook runs. There are no user-facing
scheduled tasks: recurring work is an Agent Bot with a timer.

## Runtime

- Each bot gets its own cloud VM.
- What wakes a bot:
  - **events:** HSR hooks (PLUGIN_ARCHITECTURE.md, Hooks);
  - **timers:** relative ("in 50 seconds") or scheduled ("daily at 2am"), on
    Harmony's scheduler (SCHEDULED_TASKS.md);
  - **continuous work:** a bot that keeps running until its job is done.
- Bots run typed HSR only, with the same sandbox and API model as the rest
  of Harmony.

## SI

Agent Bots can drive SI for big tasks, or act on their own. People never
talk to SI directly: it is internal infrastructure behind Bots.

## Memory

- The Librarian owns memory (DATA.md, Memory), for bots as for chats.
- Bots can read all of Chat's memory.
- Each bot gets its own section of the profile, and private Pages (PAGES.md)
  that Chat and Work cannot reach.
- Chat does not see what bots do. A bot surfaces anything worth keeping
  through the Librarian, which decides what enters shared memory.

## Interfaces

Bots are reachable in the Harmony app and over iMessage, through SendBlue
for now.

## Planned

- "Turn this into a Bot": promote an existing chat into a Bot.
- The Chat Bot's name is not decided yet.

## Open questions

- Where bots live in the app: the tab bar or the sidebar, and what that
  means for the Work tab once Chat and Work merge.
- The VM's lifecycle and cost: always on, or started on wake and stopped
  when idle.
