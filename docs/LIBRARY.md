# Library

The Library is where everything the account stored across its chats lives
(the `files` and `artifacts` tables, DATA.md, Files and Library and
settings). It is built the way Apple's Photos and Files show their own
collections, not as a grid of cards.

## The page

- A large title, **Library**, with the page's search field docked under it
  (it searches the part on screen by name) and the sidebar button.
- A segmented control under the title picks one of three parts: **Photos**
  (first, the part people open the Library for), **Files** and
  **Artifacts**. Each part is newest first.
- A part with nothing in it shows the system's empty view, saying what
  arrives there; while searching it shows the system's search empty view.

## Photos

Every stored picture (`mimeType` `image/…`), as the Photos grid draws a
library: square crops edge to edge, one point apart, three across on a
phone and more as the width allows, no corners, frames or names.

- A tap opens the picture in the shared image viewer (Close, Download into
  Photos, and a "…" menu with **Find in Chat**), which zooms out of the tile
  with the system's zoom transition and back into it on a swipe down.
- A long press offers **Find in Chat**: the conversation the picture was
  shared in opens.

## Files

Every other stored file, as the Files app lists them: one row each with the
type's icon (a PDF's in red), the name, then the size and when it was added
(`1.2 MB · Yesterday`), separated by inset dividers.

- A tap previews the file: a PDF paged, text in full, anything else as its
  icon with Share.
- A long press offers **Find in Chat**.

## Artifacts

The account's artifacts as cards, most recently updated first; a tap opens
one in the artifact viewer.
