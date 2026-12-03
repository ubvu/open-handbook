# Finder

A Quarto extension that turns a set of small Markdown files into an
interactive "finder": filters on the left, tiles on the right. Tiles that
do not match the selected filters are greyed out. Clicking a tile opens a
popup with its full description.

The handbook uses it for:

| Page                                                              | Data                         |
| ----------------------------------------------------------------- | ---------------------------- |
| [Data storage finder](../../guides/storage-finder.qmd)            | `finder/storage/`            |
| [Compute platform finder](../../finder/compute/index.qmd)         | `finder/compute/`            |
| [Data classification](../../guides/classification-finder.qmd)     | `finder/dataclassification/` |

## Adding a finder to a page

Enable the filter in the page's front matter and add a `.finder` div that
points to the data file:

```markdown
---
title: Data storage finder
page-layout: full
filters:
  - finder
---

Introduction text.

::: {.finder data="/finder/storage/data.yml"}
:::
```

- `data` is the path to the data file. A path starting with `/` is relative
  to the project root; any other path is relative to the page. The default
  is `data.yml` next to the page.
- Content written inside the div is shown above the finder.
- Other classes on the div are kept. Use Quarto's
  [column classes](https://quarto.org/docs/authoring/article-layout.html)
  to make the finder wider than the text, for example
  `::: {.finder .column-page data="data.yml"}`. Alternatively, give the
  whole page `page-layout: full`.

## Folder layout

All content of one finder lives in one folder:

```
finder/storage/
├── data.yml              filters and tile order
├── _filter/
│   ├── volume.qmd        "More information" text for filter `volume`
│   └── ...
└── _tiles/
    ├── yoda.qmd          one file per tile
    └── ...
```

The folder names `_filter` and `_tiles` are fixed. Because they start with
`_`, Quarto does not render the files in them as separate pages.

## data.yml

```yaml
filter:
  - volume:
    - title: "Data Volume"
    - options:
      - s: "< 1TB"
      - l: "> 1TB"
    - type: single
  - features:
    - title: "Features"
    - options:
      - hpc: "ADA HPC connected"
      - col: "Collaboration tools"
    - type: multi

tiles: [yoda, researchdrive, scistor]
```

`filter` lists the filter groups in display order. Each group has:

| Field     | Meaning                                                                |
| --------- | ---------------------------------------------------------------------- |
| key       | The name of the group (`volume` above). Used in the tile files and as the name of the description file `_filter/<key>.qmd`. |
| `title`   | Heading shown above the options.                                       |
| `options` | The choices, in display order, as `key: "label"`.                      |
| `type`    | `single` (radio buttons, the default) or `multi` (checkboxes).         |

`tiles` lists the tiles in display order. Each name refers to the file
`_tiles/<name>.qmd`.

The odd "list of single-key maps" style (`- volume:` with `- title:` below
it) is needed to keep the order of the groups and options.

## Tile files

```markdown
---
title: Yoda
filter:
  volume: ["s", "l"]
  classification: ["l", "m", "h"]
  sharing: ["n", "vu", "all"]
  features: []
---

Yoda is a platform that supports research data storage, sharing,
archiving and publishing.

<!--more-->

Safe and easy storage and sharing of data during the research process.
```

- `title` is the tile's heading and the popup's heading.
- `filter` lists, per filter group, the options this tile fits. An empty
  list (`[]`) means the tile fits none of the options of that group.
- The text above `<!--more-->` is shown on the tile. The popup shows the
  whole text, so the intro does not need to be repeated below the marker.
- Without `<!--more-->` the tile has no popup and is not clickable.
- The text is ordinary Quarto Markdown: links, lists, tables, callouts
  and headings all work.

**Always quote the option values** (`["y", "n"]`, not `[y, n]`). YAML reads
some unquoted values, such as `y` and `n`, as true/false, which breaks the
matching. The build warns about this (see [Warnings](#warnings)).

## Filter descriptions

A filter group gets a "More information" link when the file
`_filter/<key>.qmd` exists. The link opens a popup with the text of that
file; the popup's heading is the group's `title` from `data.yml`.

## How matching works

For each filter group with a selection:

- **single**: the tile matches when it lists the selected option.
- **multi**: the tile matches when it lists **all** selected options.

A tile is shown normally when it matches every group with a selection and
is greyed out otherwise. Groups without a selection do not restrict
anything. "Reset filters" clears all selections.

## Site search

The site search indexes the tile and description texts as part of the
finder page. When a visitor follows a search result to a finder page, the
tiles and filters containing the search term get a highlighted border, the
"Read more" or "More information" link of a popup with a match is
highlighted, and the page scrolls to the first match.

## Warnings

The build (`quarto render` or `quarto preview`) prints a warning, prefixed
with `[finder]`, for:

- a tile listed in `tiles` without a matching file in `_tiles/`;
- a file in `_tiles/` that is not listed in `tiles`;
- a file in `_filter/` that does not match a filter key;
- a filter group in a tile that does not exist in `data.yml`;
- an option value in a tile that does not exist in its group (this is
  also how unquoted `y`/`n` values show up);
- a missing data file.

## Common tasks

**Add a tile:** create `_tiles/<name>.qmd` and add `<name>` to `tiles` in
`data.yml` at the position where it should appear.

**Add a filter option:** add it to the group's `options` in `data.yml`, then
add its key to the `filter` lists of the tiles it applies to.

**Rename a filter key or option key:** change it in `data.yml`, in every
tile file that uses it and, for a filter key, rename `_filter/<key>.qmd`.
The build warnings show anything you missed.

**Add a filter group:** add it to `filter` in `data.yml`, optionally add
`_filter/<key>.qmd`, and add the key to every tile. A tile without the key
never matches once something is selected in that group.

## Implementation

| File             | Role                                                         |
| ---------------- | ------------------------------------------------------------ |
| `finder.lua`     | Pandoc filter: reads the data and tile files at build time and produces the HTML. |
| `templates/`     | [Pandoc templates](https://pandoc.org/MANUAL.html#template-syntax) for the layout: `finder.html` (overall), `group.html` (a filter group and its popup), `tile.html` (a tile and its popup). A page can use its own copies with `templates="dir"` on the `.finder` div. |
| `finder.js`      | In the browser: filtering, equal tile heights, opening popups by clicking a tile, search highlighting. |
| `finder.css`     | Styling.                                                     |

The popups are [Bootstrap modals](https://getbootstrap.com/docs/5.3/components/modal/);
Quarto already includes Bootstrap. `finder.js` moves them to the end of
the page on load, otherwise the sticky filter column and the greyed-out
tiles would show them underneath their dark backdrop.
