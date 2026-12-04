# The Bot's cloud browser

Design, not yet built. The Chat Bot gets a browser of its own that runs in the
cloud, so it can do things on websites while the person's devices are off.
The person can watch it and take it over at any time. Logins come from Alight
Passwords, and the Bot never sees a password.

## Who gets it

- The Chat Bot itself needs `com.harmony.ai.bot`. The browser needs
  `com.harmony.ai.bot_browser`. Both come with Pro and every plan above it
  (`BuiltInPlans`). The server checks them on every browser call, not just
  in the app.
- On other plans the browser tools are simply not offered to the Bot.

## Where it runs

- **One browser per account, on ACS.** It runs in an ACS guest of the shared
  Bot pool (`HSR.acs` compute), not in the person's own cloud computer.
  `cloud_vm` stays a Max 10x feature.
- **Light enough to keep many per host.** It uses `chrome-headless-shell`
  rather than full Chrome: no GPU, no UI process, about 100 to 150 MB of
  memory while active. Lightpanda would be lighter still, but it doesn't run
  pages like Pronote or bank sites reliably. It's worth revisiting later as a
  fast path for simple reads.
- **Started on demand, frozen when idle.** The browser starts at the first
  browser call. After 10 minutes with no Bot call and no viewer, its profile
  (cookies and local storage) is saved encrypted to the account's ACS vault
  and the process stops. The next call restores the profile, so the person
  stays signed in to their sites.
- **Shared by the Bot's work.** Hourly check-ins and tasks use the same
  browser, one at a time, through the lease below.

## How the Bot drives it

The Bot lives in HSR, so the browser is an HSR API next to `HSR.browser` (the
person's own Harmony window): `HSR.cloudBrowser`. The Chat Bot's tools are
thin wrappers over it:

| Tool | What it does |
|---|---|
| `browser_open(url)` | Opens or reuses a tab and returns its readable snapshot. |
| `browser_read(tab)` | An accessibility snapshot with numbered refs (role, name, value), Browser Use style. It's small and cacheable. |
| `browser_click(ref)` / `browser_type(ref, text)` / `browser_select(ref, option)` | Acts on a ref from the last snapshot and returns the new snapshot. |
| `browser_screenshot(tab)` | A JPEG, only when the snapshot isn't enough (canvas, captcha check). |
| `browser_sign_in(tab)` | The login flow below. It never takes or returns a secret. |

- The loop is the usual one: read the snapshot, act, read again. It runs
  over CDP from the worker to the guest.
- The person sees typing dots while it works, nothing more.
- The Bot thread shows a "View browser" entry in the Bot's menu (the target
  UI already has it) whenever a browser is alive.

## Watching and Take Over

- **Read only by default.** "View browser" opens a sheet with the live page,
  streamed from CDP `Page.startScreencast` through the server to the app at
  5 to 10 frames per second. The URL sits at the top, plus a badge while the
  Bot is acting.
- **Take Over.** The button gives the person a lease on the browser. While
  they hold it:
  - Every Bot browser call fails at once with "The person has the browser;
    wait until they release it." The Bot texts that it's waiting, and
    doesn't retry in a loop.
  - The sheet becomes interactive. Taps and drags become CDP mouse events,
    the keyboard becomes `Input.insertText`, and there are Back, Reload and
    an address field.
- **Release.** Releasing (or closing the sheet, or 5 minutes without input)
  ends the lease. It delivers a waking `browser-released` event to the Bot
  thread, so the Bot picks up where it stopped. The released event says
  what URL the person left the page on.
- **The lease is a row,** not memory in one process, so every server and
  every device agrees on who holds it: `bot_browser_lease` with owner,
  holder (`bot` or a device id), and since/expires.

## Logins with Alight Passwords

The Bot never sees, stores or sends a password, PIN or one-time code. Only
Alight Passwords and the browser page do.

1. **The Bot reaches a login.** Its snapshot shows a password field.
   `browser_sign_in(tab)` asks HSR's Alight Passwords integration
   (`HSR.passwords.logins(for: origin)`) for saved logins for the page's
   origin. That returns references only: login id, username, site name.
2. **The person approves.** The thread shows a sign-in card (lock icon, the
   site, the username, Approve / Not now), as in the Pronote example. The
   Bot's turn waits on the card, like a tool waiting for an answer.
3. **Alight Passwords fills the page directly.** On Approve, the person's
   device unlocks the login in Alight Passwords and sends the fill over an
   end-to-end encrypted channel straight to the browser guest. The guest
   types it into the fields and submits. Neither the model, the worker logs
   nor the thread ever hold it. The card turns to "Credentials submitted ✓",
   and the tool returns only `signed_in` / `failed` / `needs_code`.
4. **No saved login.** The card says "No saved password for monlycee.net"
   with "Save in Alight Passwords". That opens Alight Passwords' own save
   sheet, prefilled with the site. Once it's saved, the flow resumes at
   step 2 without the Bot asking again.
5. **Codes and PINs** (2FA, Pronote's PIN) use the same card. The person
   types them into an Alight Passwords prompt on their device, or takes over
   the browser and types them there. Never in the chat.
6. **A secret typed in the chat anyway.** The prompt already tells the Bot
   never to repeat it and to tell the person to change it. A later step
   could also redact obvious secrets before the message is stored.

## Building it, in order

1. The `bot_browser` entitlement check on the server (done in the
   entitlement list), the lease rows, and the `browser-released` event kind.
2. The guest image with `chrome-headless-shell` and a small CDP relay, the
   pool scheduler, and idle freeze/restore of profiles to the vault.
3. `HSR.cloudBrowser`, plus the Bot's browser tools and their prompt
   sections.
4. The app's "View browser" sheet: screencast first, then Take Over input.
5. Alight Passwords: `HSR.passwords` references, the sign-in card, and the
   device-to-guest fill channel. This needs the Alight Passwords team's API
   for fills that the app never reads.

## Open questions

- **Where the Bot pool's guests run:** the region per account, or one region
  to start with?
- **Alight Passwords device-to-guest fill:** does Alight Passwords already
  have a way to send a fill to a remote target, or does it need one?
- **The screencast and Take Over on macOS:** the same sheet, or a window?
