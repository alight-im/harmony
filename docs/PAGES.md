# Pages

Status: agreed with the owner on 2026-11-27.

Pages are the account's documents, Notion-like. Harmony owns them: their
storage, their format, the operations on them and the notifications that
follow a change. Apps never own pages, because Apps cannot call each other
(PLUGIN_ARCHITECTURE.md, Isolation and lifetime): when more than one App
needs the same data, the harness keeps it and every App reaches it through
Harmony. Paper (PAPER.md), Harmony's own native page editor, shows and
edits them; any App reads and changes the same pages through the same
operations, and learns of changes through hooks (PLUGIN_ARCHITECTURE.md,
Hooks).

Pages have two forms:

- the **typed form**, which is what is stored and what apps and plugins
  exchange: `pages` rows whose blocks are typed KwiftDB values (docs/DATA.md,
  Typed), never JSON text;
- the **XML form**, which is what agents (models, and Work scripts acting
  for them) read and write. Harmony converts between the two, both ways, and
  checks every XML it is given before anything is stored.

## The typed form

A page is one `pages` row (docs/DATA.md, Library and settings):

| Field | Meaning |
| --- | --- |
| `page` | Its id (lowercase UUID text) |
| `parent` | The page it sits under; nil at the top |
| `title` | Its title, not empty, at most 1,000 characters |
| `icon` | An emoji or symbol name; nil for none |
| `section` | The group it is listed under; nil for none |
| `blocks` | Its content: a list of blocks, below |
| `order` | Its position among its siblings, ascending |
| `project` | The project it belongs to; nil for none |
| `version` | 1 when created, one more on every change |
| `changedBy` | The App whose plugin made the last change; nil when the person or Harmony's own agent made it |
| `legacyBlocks` | The V1 editor JSON a page carried before migration 3, kept until its blocks next change; nil otherwise |
| `created`, `updated` | Milliseconds since 1970 |

A block is `id`, `kind`, `text`, and, by kind, `checked`, `open` and
`children`:

| `kind` | Is | Uses |
| --- | --- | --- |
| `text` | A paragraph | `text` |
| `heading1` … `heading4` | Headings, largest to smallest | `text` |
| `bulleted` | A bullet item | `text`, `children` |
| `numbered` | A numbered item; consecutive ones count up | `text`, `children` |
| `todo` | A checkbox item | `text`, `checked`, `children` |
| `toggle` | A disclosure item whose `children` show when `open` | `text`, `open`, `children` |
| `quote` | Text with a bar at the leading edge | `text` |
| `divider` | A hairline | nothing |
| `page` | A link to another page | `text` is that page's id |

`text` is Markdown limited to inline styles: `**bold**`, `*italic*`,
`<u>underline</u>`, `~~strikethrough~~`, `` `code` ``, `[link](url)` and
`$math$`. Harmony keeps it as given; the apps render it.

**Rules every stored page keeps** (checked by `harmony-page-save` and every
other write, so no form of a page can break them):

- block ids are not empty, at most 64 characters, and unique within the
  page, nested blocks included;
- `children` only on `bulleted`, `numbered`, `todo` and `toggle`; `checked`
  only on `todo`; `open` only on `toggle`; `divider` has no `text`;
- a `page` block's `text` is a page id;
- at most 10,000 blocks in all, nesting at most 8 levels deep, at most
  100,000 characters of `text` in one block.

A write that breaks a rule is refused with the rule it broke and the block's
id, and nothing is stored.

## The XML form

What an agent reads, and writes back, for one page:

```xml
<page id="0d6c…" version="7" title="Launch plan" icon="🚀" parent="5a1e…" order="2" updated="1796000000000">
  <heading1 id="h1">Goals</heading1>
  <text id="t1">Ship **pages** by Friday.</text>
  <todo id="c1" checked="true">Write the spec</todo>
  <toggle id="g1" open="false">Details
    <bulleted id="b1">Typed storage</bulleted>
    <bulleted id="b2">XML for agents</bulleted>
  </toggle>
  <divider id="d1"/>
  <page-link id="l1" page="9f2b…"/>
</page>
```

- The root is `page`. Its attributes are the page's fields: `id`,
  `version`, `title`, `icon`, `parent`, `order`, `section`, `project`,
  `updated`. An absent optional field is left out.
- Each block is one element named by its `kind`, except that a `page` block
  is `page-link` with the linked page's id in `page` (so it is never
  mistaken for the root). `id` is an attribute; `checked` and `open` are
  `true` or `false`.
- A block's `text` is its element's own character data; its `children` are
  its child elements. Harmony writes the text first and the children after
  it, indented. Reading, the text is every piece of character data directly
  inside the element, joined, with the whitespace at its start and end
  removed (whitespace inside it is kept).
- `<u>…</u>` inside a block's text is the underline style, not a block:
  Harmony keeps it in `text` as written. Every other element inside text is
  a block.
- The usual XML escapes (`&lt;`, `&gt;`, `&amp;`, `&quot;`, `&apos;`) and
  numeric character references are read; Harmony writes `&lt;`, `&gt;` and
  `&amp;` in text and also `&quot;` in attributes. No DTD, no processing
  instructions other than an optional `<?xml …?>` declaration, no namespaces;
  comments are skipped. CDATA sections are read as text.

**Writing a page from XML** (create and update):

- `version`, `updated` and `id` are read but are not fields an agent sets:
  - on update, `id` must be the page being updated, and when `version` is
    given it must be the page's current version, or the update is refused
    with "The page changed since you read it (version 7, now 8). Read it
    again." An update without `version` replaces the page whatever changed;
  - on create, a given `id` must not exist yet (else refused); without one,
    Harmony makes one.
- A block without `id` gets a new one. Every other rule is the typed form's.
- An unknown element, an unknown attribute, a malformed document, text
  outside a block, more than one root, or an XML larger than 4 MiB is
  refused with the line and column where it was found. Nothing is stored
  unless the whole page is valid.

The page list an agent reads is one element per page, all of them, in tree
order (each page followed by its children, siblings by `order`):

```xml
<pages>
  <page id="5a1e…" version="3" title="Work" order="1" updated="…"/>
  <page id="0d6c…" version="7" title="Launch plan" icon="🚀" parent="5a1e…" order="2" updated="…"/>
</pages>
```

## Operations

| Operation | Who | Does |
| --- | --- | --- |
| list | apps, plugins, agents | Every page of the account without its blocks (`harmony-pages` answers them with blocks to apps) |
| read | apps, plugins, agents | One page, whole |
| create | apps, plugins, agents | Adds a page after its siblings unless an `order` is given |
| update | apps, plugins, agents | Replaces a page: fields and blocks; optional version check |
| delete | apps, plugins, agents | Deletes one page; its child pages stay as they are (they keep a `parent` that no longer exists and show at the top) |

Every write goes through one mutation, `harmony-page-save` (create and
update) or `harmony-page-delete`, or their server-only twins the worker uses
for chat tools (`harmony-page-write`, `harmony-page-remove`), so the rules
above, `version`, `changedBy` and hook delivery hold whoever writes.

- **Apps** (the Harmony apps, Paper among them, and App UIs through their
  host) use the `harmony-pages` query and the two mutations, with typed
  blocks.
- **App plugins and Work scripts** use `HSR.pages` (HarmonyHSR):
  `list()` answers `[HSRPage]` (fields without blocks), `outline()` the
  page list XML, `read(id)` the page XML, `create(xml)` the new page's id,
  `update(xml)` answers the new version, `delete(id)`. The tunnel agent
  converts with Harmony's own codec (`PageXML`, HarmonyCore) and stores
  through the mutations; a change made from an App's plugin carries that
  App as `changedBy`.
- **Chats** get four model tools, in every reply: `page_list` (the page list
  XML), `page_read` (`page`: an id; the page XML), `page_create` (`xml`;
  answers the new id) and `page_update` (`xml`; answers the new version).
  A refused write answers the model with why, and the reply goes on. Paper's
  Ask AI attaches a page as its XML, and a chat whose agent used the pages
  shows Paper in its toolbar (PAPER.md, Paper in chats).

## Hooks on pages

The first hook event is `page.updated`. It fires once per committed change
of a page: created, updated or deleted. A hook carries no page data: only
which page, which version and what kind of change. An App that wants the
page reads it, with its own access, at the time it runs, so a notification
can never hand out data its App could not read, and never hands out a copy
that is already stale. Delivery is in PLUGIN_ARCHITECTURE.md, Hooks.

A change an App's plugin makes does not notify that same App's hooks, so a
hook that edits the page it was told about does not call itself again.

## Migration 3: typed blocks

Pages before migration 3 kept `blocks` as JSON text. Migration 3
(`pages-typed-blocks`, docs/DATA.md, Database migrations) remakes `pages`
with the typed schema and carries every row across:

- `blocks` that is empty or only whitespace becomes no blocks;
- a JSON array whose every element is an object with a string `id` and a
  `type` from the kinds above becomes those blocks, field for field
  (`type` is `kind`; `children` the same way, recursively); fields a kind
  does not use (`checked` on a non-`todo`, a divider's text) are not
  carried;
- any other valid JSON is V1's editor format: each top-level element with
  text becomes one `text` block of that text (the text of `text` fields, else
  of `content`, `children`, `inlineContent` and `runs`, joined, as V1's
  editor showed it), with ids `v1-1`, `v1-2`, …; the original JSON is kept in
  `legacyBlocks` until its blocks next change, so nothing is lost;
- JSON that does not parse, or a converted page that breaks a rule, fails
  the migration, which lists the pages and rolls back.

Every page gets `version` 1 and no `changedBy`.
