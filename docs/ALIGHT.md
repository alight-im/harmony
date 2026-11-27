# Alight

Alight shows and edits the account's pages (PAGES.md), Notion-like, as one
of Harmony's Apps (PLUGIN_ARCHITECTURE.md, Harmony's Apps): its UI runs as
Wasm in the App host, its HSR plugin lets Work read and change the same
pages through `HSR.pages`. Harmony owns the pages; Alight is their first
App. Every surface
uses Liquid Glass as Apple's guidelines use it: glass for the controls that
float over content (bars, toolbars, buttons, the block menu), never for the
content itself.

## Home

Top to bottom:

- **Tab bar** floating at the top, glass: the account's avatar (a circle with
  its initial), then capsule tabs **Home** (selected), **Chats**,
  **Calendar**, **Inbox**. Home shows the page tree. Chats, Calendar and
  Inbox are reserved and show "Coming soon" until specified.
- **Page tree**: each top-level page as a row (icon, title); a page with
  children has a disclosure chevron, expanded or collapsed, and its children
  indented under it. An expanded page without children shows "No pages
  inside" in secondary text. Tapping a row opens the page.
- **Bottom bar** floating over the content, glass: a circular **search**
  button (filters the tree by title as you type), an **Ask AI** capsule, and
  a circular **new page** button (creates "Untitled" at the top level and
  opens it in editing).

## A page

- **Navigation bar**: back, the page's title with its parent's title under
  it, and a "…" menu (Rename, Change icon, Move, Delete).
- **Content**: the title as a large heading, then the blocks.
- **Bottom bar**: the same glass bar as Home.

### Blocks

A page and its blocks are Harmony's, not Alight's (PAGES.md): Alight shows
and edits the typed blocks of `pages.blocks` (PAGES.md, The typed form),
reads them with `HarmonyPages` and saves them through its host, which calls
`harmony-page-save`. Alight keeps no page format or page rule of its own.

### Editing

Tapping a block edits it in place with a native rich-text editor; the
keyboard carries a glass toolbar, a capsule with two modes:

- **Actions**: Ask AI, **+** (block menu), **Aa** (formatting mode),
  turn into, undo, comment, mention (@ a page), and dismiss the keyboard.
- **Formatting** (from **Aa**): back to actions («), text color, bold,
  italic, underline, strikethrough, link, code, math, dismiss.

**+** replaces the keyboard with the block menu: "Basic blocks" as a
two-column grid of tiles (icon and name): Text, Heading 1, Heading 2,
Heading 3, Heading 4, Bulleted list, Numbered list, To-do list, Toggle list,
Page. Choosing one turns the current block into it, or for Page creates a
child page and inserts a link to it. Return splits the block; Backspace at
the start of an empty block deletes it.

### Ask AI

**Ask AI** (Home, a page or the keyboard toolbar) is a host call: Harmony
closes Alight, returns to its home screen with a new chat and puts
`@Alight ` in the composer, the cursor after it, the keyboard up. From a
page it also attaches the page, as its XML (PAGES.md, The XML form), so the
chat has it in context.

## What the App UI wire gains

Each is a node kind written by hand on both ends (`HarmonyPluginWire`,
the host's renderer, `HarmonyPluginKit`'s views) until Harmony runs on
Kios, when the App's KwiftUI archive will reach the host's KwiftUI as it is.
Alight needs:

- **Glass**: a look `glass(shape:, tint:, interactive:)` (capsule, circle or
  rounded rectangle); the host draws it with its platform's Liquid Glass.
- **Symbols**: a node `symbol(name:, size:, weight:)` drawing one of the
  platform's symbols by name; a missing name draws nothing and is logged.
- **Rich text editor**: a control `richText(text:, prompt:, style:)` whose
  `text` is the block Markdown above; the host edits it natively and
  writes back each change; the App asks it to apply a style to the
  selection (`applyStyle`).
- **Keyboard toolbar**: a node whose children the host shows over the
  keyboard while one of the App's editors is focused; and a **keyboard
  replacement** (the block menu) the App can show in the keyboard's place.
- **Host calls**: `ask(app:, attachPage:)` (Ask AI above).

## App UIs in chats

A chat keeps the App UIs opened from it (`conversations.openedApps`, the App
ids in the order first opened): opening an App's UI from a chat (Try on its
page, an `@App` mention, or a model's call to an App with a UI) adds it.

- The chat's header shows each such App's icon, small and circular, between
  the new-chat button and "…".
- Its UI stays loaded while the chat is on screen: tapping the icon shows it
  in a sheet (medium and large detents), live, used as normal; closing the
  sheet keeps it running for the next tap. Leaving the chat unloads it.
