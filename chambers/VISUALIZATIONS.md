# Visualizations for public consumption

This is the specification for visualizations meant to be read by people outside
the project: in articles, talks, and on the project website. It does not
govern chambers' internal dashboards (`/linking`, `/linking/tiers`, the case and
work pages), which can stay quick and utilitarian, though they may borrow from it.

## Where they are built

A public visualization is drafted inside chambers, which serves both the page
and its data from the database, and is published on the Hugo website
(`website/`), where it is entirely static: the chart module bundled by Hugo,
the data a JSON file beside it, no call to chambers or the database. The Field
Code network (issue #117) was the first to make the move. Write a draft so
that the move is cheap:

- The chart code should depend only on JSON fetched from a URL. Don't let
  it read Go template values, other than the URL itself.
- Keep everything that sets the look and feel (fonts, sizes, colours, margins) in
  the shared style module rather than in each chart.
- Keep the code for each chart in its own module, with functions that take the
  data and the options and return a node, and that read nothing from the page.

### Drafts in chambers

- Page: `/viz/<name>`, template `templates/viz_<name>.html`.
- Data: `/api/viz/<name>`, written with `writeJSON` (see `linking.go`), following
  the 503 convention of `apiError` for a view that is not populated yet.
- Shared style module: `static/viz/style.js`. It exports the typefaces, the
  colours (the registry below), the type sizes, the `plotStyle` every
  `Plot.plot` call takes, a stylesheet for the anatomy and controls (classes
  `viz-title`, `viz-subtitle`, `viz-caption`, `viz-source`, `viz-cite`,
  `viz-notes`, `viz-controls`, the toggles and the two-handled year slider),
  and the number formats. `ensureStyles()` loads the fonts and the stylesheet
  once.
- Chart module: `static/viz/<name>.js`, with a `summarize(data, options)` that
  reduces the JSON to what the chart shows and the words for the title and
  subtitle, a `chart(summary, {width, height})` that returns Plot's figure, and
  a `table(summary)` for the accessible table.
- Add each visualization to the "Draft public visualizations" section of
  `home.html`; the navbar's "Draft visualizations" links there. The page's
  `Section` is `viz`.
- Keep the view's state (the selection, the years) in the query string, so a
  view can be shared.

### Published on the website

Everything a visualization needs is in three places under `website/`, each
named for it:

- `content/visualizations/<name>/index.md`: the page. Its front matter gives
  the title, the `description` (one sentence, which is also the caption until
  the chart loads), the `listing` (Markdown for the home page's list), and a
  `viz` map: `name`, `size` (`fullscreen` or `viewport`), `original` (the
  published work it derives from, if any), `source`, and `citation` and `doi`
  (how to cite the visualization itself; until both are given the page says
  they are to come). The body is the notes. `thumbnail.png` beside it is the
  picture in the lists and the social card. `hugo new
  visualizations/<name>/index.md` starts one from `archetypes/visualizations.md`.
- `assets/viz/<name>/`: `index.js`, the entry module, which finds its place on
  the page, fetches the data and wires the controls; the chart module or
  modules it imports (`chart.js`); and `data.json`, the data, bundled into one
  file by a program under `scripts/` that documents its source. Hugo serves
  `data.json` as a fingerprinted static file and gives the module its URL.
- `layouts/partials/viz/controls/<name>.html`: the markup of the controls, if
  it has any.

What they share:

- `layouts/visualizations/single.html` is the page (a slim bar in place of
  the site's header, then the figure, then the site's footer), and
  `layouts/partials/viz/figure.html` the figure: it writes the anatomy, builds
  the entry module with `js.Build`, and marks each element the module fills
  with `data-viz-part`. A visualization needs no template of its own.
- `assets/viz/lib/page.js` is the page's side of every entry module: `mount`
  (the root and its parts), `getJSON`, `queryState` (the view in the query
  string), `sizeChart` (a full-screen chart takes the window down to its
  caption; a viewport chart takes its aspect).
- `assets/viz/lib/style.js` and `census.js` are the shared look and feel and
  the regions. They are copies of chambers' `static/viz/style.js` and
  `census.js`, since neither build can read the other's tree; the copies must
  be identical, and `go test ./chambers/` fails when they differ. Change both.
- Libraries are npm packages in `website/package.json`, imported by name
  (`import { select } from "d3-selection"`) and bundled by Hugo. Run `npm ci`
  in `website/` before `hugo` (the `Makefile` and the `Dockerfile` do). Import
  the D3 modules a chart uses rather than all of `d3`, which keeps the bundle
  small. Nothing is loaded from a CDN but the typefaces.
- The home page and `/visualizations/` list every page of the section,
  newest first; a page with `draft: true` is left out of a production build.

To move a draft from chambers: copy its chart module to
`assets/viz/<name>/chart.js` and change its imports (the libraries by package
name, the shared modules from `../lib/`); write `index.js` from the script of
its chambers template, using `lib/page.js`; write the program that bundles its
data out of the database into `data.json`; add the page and the controls; then
remove the page, its API and its module from chambers and point the draft's
card on chambers' home page at the published page.

## Before starting one

Ask whether the visualization is **full screen** (the chart is the page, sized to
the window) or **in the viewport** (constrained to the normal width of a page
of prose, like a figure in an article). Don't start until that is settled.

## Library

Use [Observable Plot](https://observablehq.com/plot/). Import it the way the
chambers pages already do:

```js
import * as Plot from "https://esm.sh/@observablehq/plot@0.6?bundle-deps";
```

Use D3 only where Plot can't do what is required (a force layout, a custom
projection, an interaction Plot doesn't support). Plot's output is SVG, so mixing
D3 into a Plot chart is acceptable when a chart needs a single D3 addition. A
chart in chambers that is all D3 imports it the same way:

```js
import * as d3 from "https://esm.sh/d3@7.9.0?bundle-deps";
```

On the website the libraries come from npm instead (see above), as the Field
Code network's do.

## Data

Visualizations consume JSON: a plain array of flat objects, one per mark
(`[{"year": 1850, "jurisdiction": "US", "citations": 1234}, …]`). Field names
are `snake_case`, matching the database columns. Do the aggregation in SQL (a
query or a materialized view), not in the browser; the browser should only
reshape the data for Plot. The title, subtitle, source and notes are part of the
page, not the data.

On the website the data is one static file, `assets/viz/<name>/data.json`: an
object of such arrays when a chart needs more than one, as the Field Code
network does (`codes` and `borrowings`, from the compendium of Funk and
Mullen's "The Spine of American Law", by `scripts/field-code-network`). Leave
out of it what the chart does not show: the file is the reader's download.

## Anatomy

Every public visualization has, in this order:

1. **Title** — what the chart shows, in a few words.
2. **The controls and the legend**, if it needs them.
3. **The chart.**
4. **Caption** — the finding or the claim the chart supports, in a sentence or
   a few. Where the chart has a selection, the caption says what is selected,
   and so changes with the view; it sits below the chart so that the chart
   does not move when it does. (The drafts in chambers set this above the
   chart, as a subtitle.)
5. **Notes** — only what a reader needs in order to read the chart: what a
   mark is and how to use the controls. The method belongs to the work the
   visualization cites, not to a paragraph under it.
6. **Original and source** — the published work the visualization derives
   from, cited in full, and where the data comes from.
7. **Suggested citation** — how to cite the visualization itself, with its DOI.

There is no link to download the data.

## Look and feel

- **Typeface:** IBM Plex Sans, the face of both the website and chambers, for
  titles, labels, and annotations. Use IBM Plex Mono, or Plex Sans with
  `font-variant-numeric: tabular-nums`, for numbers on axes and in tooltips so
  that they align. Load both from Google Fonts.
- **Sizes:** title larger and bold (700), subtitle at body size in regular weight,
  axis labels and source/notes smaller and muted. Define these once in the shared
  style module.
- **Colour:** use the D3 and Observable colour schemes (`d3-scale-chromatic`,
  which Plot exposes via `scheme`): a categorical scheme such as `observable10` or
  `tableau10` for categories, a sequential scheme for quantities, and a diverging
  scheme for quantities with a meaningful midpoint. The website's accent is
  purple (`#ba02e8`), which chambers shares; it is not yet fixed for any category in charts.
- **Consistency:** once a category has a colour, it keeps it in every chart.
  Record each decision in the colour registry below.
- **Jurisdictions:** a state is coloured by its region, of which there are six,
  a hodgepodge of the Census Bureau's regions and divisions: New England and
  the Mid-Atlantic (the Northeast's two divisions), the Midwest and the South
  (each Census region whole), and the Mountain West and the Pacific West (the
  West's two divisions). Each has one colour of `observable10`, the two
  Northeast groups the scheme's two blues. The District of Columbia is in the
  South, as the Bureau has it; Dakota Territory goes with the Dakotas. The
  federal courts, the United Kingdom, and the territories and tribal courts are
  outside the regions and have colours of their own from the same scheme; the
  federal courts and the United Kingdom, often the longest bars, take its two
  most vivid, yellow and red-orange. The
  regions and the map from `cap.jurisdictions` slugs are in
  `static/viz/census.js`, the colours in `style.js` under `groupColors`; a
  chart that colours jurisdictions imports both rather than defining its own.
  Pair the colour with the region's name in the tooltip or a table column:
  nine colours do not all survive colour blindness.
- **Restraint:** light grid lines or none, no chart borders, no 3-D, no
  gradients that encode nothing. Label lines and series directly where that is
  clearer than a legend.
- **Dark mode:** not decided. Don't build for it yet, but keep colours in the
  shared module so it can be added later.

## Interactivity

Add interactivity when it helps a reader: tooltips (Plot's `tip` mark) on dense
charts where values can't be labelled, hover highlighting of one series among
many, filters or toggles where the reader needs to compare subsets. A chart
whose point is clear without interaction should not have it. Every interaction
must be usable by keyboard as well as mouse and touch.

## Accessibility

- Give the SVG an `ariaLabel` and `ariaDescription` (Plot options) that say what
  the chart shows and its main finding, not just its type.
- Provide the data behind the chart as an accessible table, hidden visually
  (Bootstrap's `visually-hidden`) or behind a "Show the data" disclosure.
- Never encode a distinction by colour alone; pair it with position, a direct
  label, shape, or dash pattern. Check that the colours are distinguishable with
  the common forms of colour blindness.
- Text and marks meet WCAG AA contrast against the background.
- Respect `prefers-reduced-motion`: no animated transitions when it is set.

## Size

Target tablets and larger: the chart must work at 768px wide and up. Supporting
phones is welcome but not required. Make charts responsive to their container's
width (re-render on resize) rather than fixing a pixel width. A full-screen chart
fills the window of a laptop or a tablet, from the title down to the caption,
which stays in view; a viewport chart fills the page's content column.

## Export

Not required yet. SVG export may be wanted later; since Plot renders SVG, keep
all styling as attributes or inline styles on the SVG rather than page CSS, so
that an exported SVG looks like the chart on screen.

## Colour registry

The colours assigned to particular categories, so that they stay the same from
chart to chart. Add a row whenever a visualization fixes one.

| Category | Colour | Scheme / source | First used in |
| -------- | ------ | --------------- | ------------- |
| New England | `#4269d0` | `observable10` blue | `/viz/jurisdictions` |
| Mid-Atlantic | `#97bbf5` | `observable10` light blue | `/viz/jurisdictions` |
| Midwest | `#3ca951` | `observable10` green | `/viz/jurisdictions` |
| South | `#9c6b4e` | `observable10` brown | `/viz/jurisdictions` |
| Mountain West | `#a463f2` | `observable10` purple | `/viz/jurisdictions` |
| Pacific West | `#6cc5b0` | `observable10` teal | `/viz/jurisdictions` |
| The federal courts of the United States | `#efb118` | `observable10` yellow | `/viz/jurisdictions` |
| The United Kingdom | `#ff725c` | `observable10` red-orange | `/viz/jurisdictions` |
| Territories and tribal courts | `#9498a0` | `observable10` grey | `/viz/jurisdictions` |
| Field code (a draft of New York's Field Code) | `#e41a1c` | `schemeSet1` red, as in the article's figure 5 | the Field Code network |
| Original borrower (one step from a Field code) | `#377eb8` | `schemeSet1` blue | the Field Code network |
| Subsequent borrower (two or more steps) | `#4daf4a` | `schemeSet1` green | the Field Code network |
| Did not borrow (no step reaches a Field code) | `#984ea3` | `schemeSet1` purple | the Field Code network |
| New York, set apart from the Mid-Atlantic when a chart colours by region | `#e41a1c` | `schemeSet1` red, the Field code's, since the Field codes are New York's | the Field Code network |
| American cases, the United States whole (a chart that splits citations only into US, UK and unknown) | `#4269d0` | `observable10` blue, New England's, since such a chart shows no regions | `/viz/stephen` |
| English cases (UK), in the same split | `#ff725c` | `observable10` red-orange, the United Kingdom's | `/viz/stephen` |
| Unknown jurisdiction (no case or reporter identified) | `#9498a0` | `observable10` grey, the territories', since such a chart shows no territories | `/viz/stephen` |

Only the pink (`#ff8ab7`) of `observable10` is still free. The lighter
colours (`#97bbf5`, `#6cc5b0`, `#ff725c`, `#efb118`, `#9498a0`) are below 3:1
against white, so a mark in one always carries a direct label. The four
colours of the Field Code network are the ones the published figure used,
kept so that the chart and the figure read as one; they colour categories
of a code's descent, which no other chart shows, and sit near the
`observable10` blue, green and purple of New England, the Midwest and the
Mountain West, so a chart that shows both regions and descent will need one
of the two recoloured. In `style.js` they are `borrowingColors`.
The US, UK and unknown split of the Stephen on Pleading chart reuses three
`observable10` colours already in the registry rather than the last free
pink, which sits too close to the UK's red-orange; it is `citedColors` in
`style.js`. A chart that shows both the regions and that split would need
the United States recoloured.
