# HarmonyBrowser / HarmonyAI

Status: agreed with the owner on 2026-11-25; being built.

Harmony is not an app with a browser — it is a browser-class shell in which
the AI is one citizen among others. Arc is the shape of the ambition: spaces,
a lateral spatial model, the browser as the home you land in. Safari 27 is
the design reference for the browser UI: when a browser-interface decision
is open, do what Safari 27 does. This document is the law for all of it.
Where it is silent, the decision is a question for the owner, not an
implementation freedom.

## The spatial model

The shell is a horizontal strip of **spaces**. A space is a full-screen
world. Two kinds exist:

- **AI space** — the conversations. Exactly one.
- **Browser spaces** — one or more, each with its own tabs, its own visual
  identity (name, color or icon), its own session state. Arc's model: a
  space is a context (work, personal, a project), not a window.

Horizontal swipe moves along the strip: space to space, AI among them as
one more place, not a mode bolted on. The strip order is the user's and is
part of synced state. On touch the gesture is an edge-to-edge horizontal
swipe; on trackpad the equivalent horizontal pan; on keyboard a shortcut
cycles. Vertical structure inside a space never competes: within a browser
space, vertical scrolling is the page's; within the AI space, the
conversation's.

By default the shell opens in the browser — the space the user last left,
or their first browser space. A setting (`Open in`, browser/AI) chooses
where a cold start lands. The browser is the default.

## Settings is a page, not a surface

On desktop (macOS, iPadOS) there is no separate settings window. Settings
is a page: it opens as a browser tab in the browser spaces, or as a page in
the AI space, depending where it was invoked from. It renders like a page,
navigates like a page, closes like a page. The iOS app keeps its own
settings presentation (iOS browser is a separate app, below).

## Platform shape

- **macOS and iPadOS**: one app, the full shell — AI space plus browser
  spaces, settings as a page. iPadOS is the same product as macOS, not a
  reduced one.
- **iOS**: the browser is **its own app**, sharing an app group with the
  Harmony AI app. The group container carries what both need: account,
  sync identity, cookies and credentials (Harmony owns them — see engines),
  space definitions and order, per-site engine choices. The two apps are
  one product in two processes because iOS demands it, not because they
  are different products.
- **Windows and Linux**: the shell with WebKit as the baseline engine.
  Nothing POSIX-only anywhere; this holds for the browser too.

## Engines — Harmony owns the session

This is the load-bearing design decision of the whole browser.

**The engine is replaceable; the session is not.** Cookies, credentials
and site data belong to Harmony, not to any engine. An engine is a
renderer Harmony feeds: when a tab loads, Harmony injects the cookies and
credentials for that origin into the engine; when the page mutates them,
Harmony harvests the mutations back into its own store. No engine is the
system of record for anything.

Engines:

- **WebKit** — everywhere, the baseline. WKWebView on Apple platforms;
  WebKit on Windows and Linux.
- **Ladybird** — a full peer engine on Linux and macOS. Not a demo, not a
  beta toy: a core commitment. Ladybird today is alpha and is not an
  embeddable library; integrating it is real work — driving its process
  architecture from Harmony or upstreaming whatever embedding surface it
  lacks. That work is part of this spec, not a caveat outside it.

**Per-site engine choice with hop-back** is why a person can actually live
on a new engine: every site has an engine choice (default: the global
default). When a tab crashes, renders wrong or misbehaves in Ladybird, one
action reopens the same page in WebKit — signed in, because Harmony owns
the session, so the hop costs nothing. The choice is saved per site: a
site hopped to WebKit stays on WebKit until the user hops it back. This is
the only sane way for people to switch to a different engine, and it is
the law of this browser: no all-or-nothing engine setting, ever.

Engine failure is an expected case, not an error path. A renderer crash
offers the hop inline where the page would be; it never takes the space
down, never loses the tab.

## Data model

Synced through KwiftDB like everything else (docs/DATA.md is the law for
tables and functions; browser tables are registered there when built):

- **spaces**: id, owner, kind (browser), name, identity (color/icon),
  order in the strip relative to the AI space, per-space engine default.
- **tabs**: id, space, URL, title, position, pinned-or-not, engine choice
  for its site (inherited or overridden), last-active. Open tabs are
  synced state: a space is the same space on every device class that
  runs it.
- **site engines**: per-site engine choice, set by hopping, cleared by
  hopping back.
- **cookies and credentials**: owned by Harmony, in the shared store —
  synced and, on iOS, shared through the app group. Engines are
  stateless consumers of it.

History is local-first and syncs like memory does — but that is its own
decision when it is built, not now.

## KwiftUI remote rendering — attach/detach

When KwiftUI's remote system exists, browser and AI stop being views in
one process and become detachable worlds: one or more **host** processes
host rendering, diffing, virtually everything; the process holding the
KwiftUI tree owns the actual app and sends views to the hosts. The
user-facing semantics, specced now so the mechanism can catch up later:

- **Detach** splits the shell in two: a new host process starts, and the
  detached world (a browser space, the AI space) lives in its own window
  with its own process lifetime. Closing one never ends the other.
- **Attach** merges them back: the two views become one strip again,
  state and scroll positions intact, as if never apart.
- Attach/detach is a first-class verb on every space, not window
  management chrome. The strip is the truth; windows are projections of
  it.

The mechanism is deliberately unspecified here — inventing it before
KwiftUI's remote system exists would be guessing. What this spec fixes is
the semantics any mechanism must deliver.

## What does not exist yet

Reading order for implementation, each phase shippable:

1. **Browser spaces in the macOS shell, WebKit only** — the strip,
   horizontal swipe, browser-first landing, settings as a page. The
   skeleton everything hangs from.
2. **The iOS browser app** — own app, shared app group, Safari 27
   design language. Custom iOS UI; the strip model adapted to a phone.
3. **The session layer** — Harmony-owned cookies/credentials, engine
   injection/harvest. Valuable and testable with WebKit alone; built
   before Ladybird because Ladybird is impossible without it.
4. **Ladybird as a peer engine** — Linux/macOS, per-site hopping.
5. **Windows** — WebKit baseline.
6. **KwiftUI attach/detach** — when KwiftUI's remote system is real.

iPadOS rides phase 1 (it is the macOS product). Nothing in a later phase
revises an earlier phase's spec — it extends it.
