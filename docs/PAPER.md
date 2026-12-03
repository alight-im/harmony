# Paper

Status: agreed with the owner on 2026-11-28. Paper was Alight, a Wasm App;
it is now a native Harmony feature.

Harmony Paper shows and edits the account's pages (PAGES.md), Notion-like.
It is part of Harmony, not an App (PLUGIN_ARCHITECTURE.md, Harmony's Apps):
a native SwiftUI feature of the Harmony app (`App/Sources/HarmonyApp/Paper`)
on iPhone, iPad and the Mac, reading and writing the pages directly through
`HarmonyClient` (`PagesModel`). Agents reach the same pages through
Harmony's own page access (PAGES.md, Operations): the chat page tools and
`HSR.pages` in Work. Paper keeps no page format or page rule of its own: it
shows and edits the typed blocks of `pages.blocks` (PAGES.md, The typed form)
and saves every change through `harmony-page-save` and `harmony-page-delete`.

Every surface uses Liquid Glass as Apple's guidelines use it: glass for the
controls that float over content (bars, toolbars, the keyboard toolbar, the
block menu, buttons over the page), never for the content itself (the page,
its blocks, the tree, search results).

## Where Paper lives

- **The sidebar** lists **Paper** (on the Mac, iPad and iPhone) among the
  page links (Apps, Images); it opens Paper on the main surface.
- **A chat** shows Paper's icon in its toolbar once an agent in it used the
  pages (Paper in chats, below).
- **Ask AI** in Paper goes back to Harmony's chats (Ask AI, below).

## Layout

In a compact width (iPhone, a narrow iPad window, the chat sheet) Paper is a
navigation stack: Home, then the pages opened from it. In a regular width
(iPad, the Mac) it is two columns: Home on the leading side, about 320
points wide, and the open page beside it; Home's tree highlights that page.

## Home

Top to bottom:

Home is a plain list on iPhone (a sidebar list on the Mac): its rows and
section titles sit at the system's layout margins, in line with the title
and the search field.

- **Title** "Paper", with a **Sort menu**: Manual (the pages' `order`),
  Title, Last edited. There is no expand-all or collapse-all: the tree is
  opened page by page.
- **Favorites**: the pages the person starred, in the order starred, as
  rows (icon, title). Hidden while there are none. A page shows an icon
  only when one was set for it; a page without one shows its title alone.
- **Recents**: the ten pages opened last on this device, newest first, as
  rows like Favorites (icon, title), the same context menu. Hidden while
  there are none.
- **Pages**: the page tree. Each top-level page is a row (icon, title,
  and a disclosure chevron at the trailing edge), its children indented
  under it while expanded. Every page has a chevron, as in Notion's
  sidebar; it sits at the trailing edge, so top-level pages line up with
  Recents. An expanded page with no pages inside shows "No pages inside"
  in secondary text under its title. Tapping a row opens the page. Each
  row has a context menu:
  Open, Add page inside, Add to Favorites (or Remove from Favorites),
  Rename, Change icon, Duplicate, Move to…, Delete. A page is dragged onto
  another page to move it inside, or between two rows to put it there among
  those siblings (Reordering, below).
- **Bottom bar** floating over the content in a compact width: a narrow
  **+ New page** capsule at the trailing edge, filled with the label color
  like Claude's new-session button (creates "Untitled" at the top level and
  opens it). On Home that is all; an open page also has an **Ask AI** glass
  capsule before it. Search is the field at the top of Home. In two
  columns Home's toolbar has **New page** and the search field is at its
  top.

A page whose `parent` names a page that no longer exists shows at the top
(PAGES.md, Operations). The empty account shows "No pages yet" with a
**New page** button.

Favorites and recents are this device's (kept in its preferences, keyed by
the account); they do not sync.

## Search

The search field at the top of Home searches every page: tapped, it takes
the keyboard, and results update as the person types. While search is open the
bottom bar slides away (animated, never instantly), and slides back when it
closes. A page matches when every
word of the query is in its title or in its blocks' text (case and
diacritics ignored). Results list title matches first, then content
matches, each newest edit first; a result shows the page's icon, title, its
parent's title, and for a content match the matching block's text with the
words highlighted. Choosing a result opens the page scrolled to that block.
An empty query shows Recents.

## A page

- **Navigation bar**, as in Notes: back (compact width); the page's title
  only once its large heading has scrolled away (never twice on screen);
  while nothing is being edited, a **favorite** star and a "…" menu:
  Add page inside, then Rename, Change icon, Move to…, Duplicate, Select blocks, Copy as
  Markdown, Ask AI about this page, Delete, and last, as a plain line,
  "Edited <relative time>" (with "by <App>" when the last change came from
  an App's plugin). While a block or the title is edited it shows **undo**,
  **redo** and **Done** (puts the keyboard away) instead. The page itself
  shows no edit time. Delete asks first ("Delete "<title>"? Its pages
  inside are kept and move to the top.").
- **Breadcrumbs** above the title: each ancestor's icon and title, tappable,
  root first; hidden for a top-level page.
- **Icon and title**: the icon large when the page has one (tap: change
  it; a page without one shows no placeholder, Change icon is in the "…"
  menu), then the title as a large bold heading, editable in place. An empty
  title saves as "Untitled".
  Changing the icon opens a sheet: a bare text field (no box or
  background) where typing or pasting an emoji picks it at once, over a
  grid of common emoji; **Remove** when the page has one.
- **Blocks**, then an empty area: tapping below the last block focuses it
  if it is an empty text block, else adds a text block and focuses it.
- **Bottom bar**: in a compact width, the same glass bar as Home while no
  block is being edited.

The page saves itself (Saving and changes from elsewhere, below).

### Saving and changes from elsewhere

Paper works like Notion: the last write wins and a change from elsewhere
merges in live. There is no conflict banner and nothing to choose.

- An edit is saved half a second after the last keystroke, when the page
  closes and when the app goes to the background. Each save carries the
  version it was made on (`expectedVersion`), so the server never stores
  an edit over a version it did not see.
- A version stored elsewhere (an agent, another device, Home's rename) while
  nothing here is unsaved shows at once.
- One that arrives while edits here are unsaved is merged into them, and
  the merge is saved on that version. Paper keeps the version its edits
  started from (the base) and compares both sides with it: the title, the
  icon and the place (parent and order) each take the side that changed
  them; blocks are matched by id, each block's content takes the side that
  changed it, blocks follow the other side's order with the blocks added or
  moved here placed after the block they follow here, and blocks deleted on
  either side are gone (a block changed here but deleted there is kept).
  When both sides changed the same field or block, this device's change
  wins, as it is the later write.
- A save refused because the page changed first merges the newer version
  the same way and saves again (up to three times in a row). Any other
  failure shows as an error banner with the real error; the edits stay.
- A page deleted elsewhere while open shows "This page was deleted." over
  it.

### Blocks

Blocks are spaced so each one is an easy touch target (about 5 points
above and below each; in selection mode every block is at least 44 points
tall with a large selection circle). Each kind of PAGES.md shows as:

| Kind | Shows |
| --- | --- |
| `text` | Body text |
| `heading1` … `heading4` | Title 1, Title 2, Title 3, Headline sizes, bold |
| `bulleted` | A bullet (•, ◦, ▪ by depth) and the text |
| `numbered` | Its number (consecutive numbered blocks at the same depth count up from 1; 1., a., i. by depth) and the text |
| `todo` | A checkbox (tap toggles `checked`); checked text is struck through and secondary |
| `toggle` | A disclosure triangle (tap toggles `open`) and the text; its children show only while open; an open toggle without children shows "Empty toggle" in secondary text |
| `quote` | A bar at the leading edge and the text |
| `divider` | A hairline |
| `page` | The linked page's icon and title, underlined, as a row; tapping opens it. A link to a page that no longer exists shows "Deleted page" |

Children indent under their block, 24 points per level.

### Editing

Tapping a block's text edits it in place with a native rich-text editor (a
text view, `UITextView` on iOS and `NSTextView` on the Mac, under the
SwiftUI page). Inline styles are those of PAGES.md (bold, italic,
underline, strikethrough, code, link, math) and are shown as they look,
never as Markdown marks; the block's `text` is the Markdown Harmony stores.

- **Return** splits the block at the cursor: the text after it moves to a
  new block below, of the same kind for lists, to-dos and toggles, `text`
  otherwise. Return in an empty list item, to-do or toggle turns it into
  `text` (outdenting it first when nested).
- **Backspace at the start** of a block turns a styled block (heading,
  list, to-do, toggle, quote) into `text`; a `text` block at the start
  merges into the block above (its text appended, the cursor at the join),
  and an empty one is deleted and the cursor goes to the end of the block
  above.
- **Tab** and **Shift-Tab** (hardware keyboard; the keyboard toolbar's
  indent buttons on touch) indent the block under the one above, when that
  one takes children (PAGES.md), and outdent it.
- **Markdown shortcuts** at the start of a block, followed by a space: `#`,
  `##`, `###`, `####` (headings), `-` or `*` (bulleted), `1.` (numbered),
  `[]` (to-do), `>` (toggle), `"` (quote); `---` makes a divider.
- There are **no slash commands** and no "Type '/'" hint: an empty block
  shows only the cursor, and the keyboard toolbar's **+** and turn-into
  buttons are how blocks are added and changed.
- **Up and down arrows** at the first or last line move to the block above
  or below.
- **Undo and redo** (the navigation bar while editing, ⌘Z and ⇧⌘Z) step
  through the page's changes: text typed in one block is one step until
  the person moves to another block; every structural change (split, merge,
  turn into, move, indent, delete) is a step. The history lasts while the
  page is open.

The keyboard carries a glass toolbar, a capsule with two modes (on the Mac
the same controls float in a glass capsule over the page's bottom while a
block is edited):

- **Actions**: Ask AI, **+** (block menu), **Aa** (formatting mode), turn
  into (the block menu, turning the current block), indent, outdent and
  mention (@ a page). Undo and putting the keyboard away are the
  navigation bar's.
- **Formatting** (from **Aa**): back to actions («), bold, italic,
  underline, strikethrough, code, math and link. A style already
  on the whole selection shows selected and is removed when tapped.

**+** replaces the keyboard with the **block menu**, a glass panel at the
page's bottom (on the Mac too):
"Basic blocks" as a two-column grid of tiles (icon and name): Text, Heading
1, Heading 2, Heading 3, Heading 4, Bulleted list, Numbered list, To-do
list, Toggle list, Quote, Divider, Page. Choosing one turns the current
block into it when it is an empty `text` block (or for "turn into"), and
adds it below otherwise; Page creates a child page "Untitled" and inserts a
link to it. The menu also has "Actions": Duplicate, Move up, Move down,
Delete.

**Link** asks for a URL for the selection. **Mention** opens a page picker
(search over titles) and inserts the chosen page's title as a link to
`paper://<page id>`; while the cursor is in such a mention, the keyboard
toolbar shows an **Open** button for it.

### Selecting and moving blocks

- On the Mac each block has a **handle** (☰) at its leading edge, shown
  on hover and in selection mode; touch has no handle (the keyboard
  toolbar and the context menus reach the same actions, and in selection
  mode a block is dragged by its whole row). Dragging the
  handle moves the block (with its children) between other blocks; the drop
  line shows where it lands, at the depth it will take.
- Tapping the handle opens its **block menu**: Turn into, and the actions
  Duplicate, Move up, Move down, Indent, Outdent, Copy as Markdown, Delete.
  The same actions are the context menu (long press on touch, secondary
  click on the Mac) of a block's bullet, number, checkbox, disclosure
  triangle, divider or page link.
- **Select Blocks** (in the page's "…" menu) enters selection mode: each block shows a selection circle; the glass bar at the
  bottom then offers Turn into, Duplicate, Indent, Outdent, Copy, Delete
  for the selected blocks, and Done.

### Pages inside pages

Pages nest like Notion's: any page holds pages (its `parent`, PAGES.md),
to any depth, and the tree, the breadcrumbs, **Move to…** and dragging all
follow it. A page's pages inside are shown on it the way Notion shows
them, as `page` blocks linking to them:

- **Add page inside** (a page's "…" menu, a tree row's context menu)
  creates "Untitled" as the last page inside it, adds a `page` block
  linking to it after the page's last block, and opens it (the tree expands
  the parent). From an open page the link goes through its editor, like the
  block menu's Page.
- The block menu's **Page** does the same at the cursor, without leaving
  the page.
- **New page** in the bottom bar stays at the top level, as Notion's new
  page does.

Moving a page (dragging it, **Move to…**) changes only its `parent` and
`order`; links to it stay where they are.

### Reordering pages

Dragging a page row onto another page row in the tree moves it inside that
page, after its children; while Home sorts manually, dropping it between
rows puts it among those siblings, with an `order` between its
neighbours'. A page cannot move
inside itself or a page inside it. **Move to…** offers the same as a list:
"Top level" and every page that is not the page itself or inside it,
searchable.

### Ask AI

**Ask AI** (a page, the keyboard toolbar) starts a new chat: Harmony
leaves Paper (closing the sheet when Paper is in one), shows its new-chat
screen with an empty composer, the keyboard up. Nothing is mentioned:
Paper is part of Harmony, not an App, and every chat already has the page
tools. It also attaches the page (Pages in chats, below), so the chat has
it in context. Home has no Ask AI: there is no page to ask about.

### Pages in chats

A page attached to a message is the page as its XML (PAGES.md, The XML
form), so the model reads it as text, under the media type
`application/vnd.harmony.page+xml; page=<page id>` (the server treats it
like any text attachment). The app never shows that XML: in the composer
and in the sent message the attachment is a **page card**, like an
artifact card: the page's icon and title over the top of the page itself
(its first blocks, small, cut off by the card and fading out). Tapping a
sent card opens the page: in the chat's Paper sheet (below), or in Paper on
the main surface elsewhere. A chat with page cards loads the pages so the
cards show them as they are now; a deleted page's card keeps the title it
was sent with.

## Paper in chats

When an agent reads or writes pages in a chat or a Work conversation, the
chat's toolbar shows Paper's icon, small and circular, between the new-chat
button and "…". An agent used the pages when one of the conversation's
messages has a call to a page tool (`page_list`, `page_read`,
`page_create`, `page_update`) or a Work script call (`run_script`,
`patch_and_run_script`) whose script uses `HSR.pages`.

Tapping the icon shows Paper in a sheet (medium and large detents), at the
page the agent last touched: the page of the conversation's last
`page_read`, `page_create` (its answer) or `page_update` call, or for a
Work script the last page id of the account named in the script, or Home
when there is none. Paper in the sheet is the whole of Paper, used as
normal. Closing the sheet keeps where it was for the next tap while the
chat is on screen; when the agent touches another page later, the next tap
opens that page. Leaving the chat forgets it.

The icon is derived from the messages the app already has: nothing about
it is stored.
