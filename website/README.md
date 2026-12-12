# The Legal Modernism website

The source of <https://legalmodernism.org>, built with [Hugo](https://gohugo.io)
(the version in `../mise.toml` and `Dockerfile`; keep the two in step). There
is no theme, no CSS framework and no JavaScript on the home page; a
visualization's page runs its own script, built from `assets/viz/`.

- `make preview` serves the site, drafts included, at <http://localhost:54321>.
- `make build` builds it into `public/`.
- A merge to `main` that changes `website/` builds the Docker image and
  deploys it (`.github/workflows/cicd--website.yml`).

The site is a hub: the home page points to the project's work, most of it
published elsewhere, and hosts the visualizations.

## Content

| What | Where | Becomes |
| --- | --- | --- |
| The introduction | `content/_index.md` (`lede` and the body) | The top of the home page |
| A publication or talk | `content/work/<name>/index.md` and `thumbnail.png` | A row of "Publications and talks" |
| A news item | `content/news/<date>-<name>.md` | A row of "Project news" and an item of the feed |
| A visualization | `content/visualizations/<name>/` | A page, and a row of "Visualizations" |
| The people | `data/contributors.yaml` | "Contributors", and the authors beside a lede |

`hugo new work/<name>`, `hugo new news/<date>-<name>.md` and
`hugo new visualizations/<name>` start one from its archetype, whose comments
say what each key is for.

Only the home page and the visualizations are pages. Work and news items are
listed on the home page and have no pages of their own (`build` in the
sections' `_index.md`), and the sections' addresses lead back to the home
page. The news feed is `/news/index.xml`; `/index.xml` is the same feed. An
item's `<guid>` is the address it would have had as a page: don't rename a
news file, or subscribers see the item again.

## A visualization's page

`layouts/visualizations/page.html` lays the page out, and its opening comment
lists the front matter it reads. From top to bottom: title, authors and lede;
controls and legend; the stage, a band the width of the window; the caption;
the body text; the suggested citation; sources and notes; related work.

The controls and the legend are slots. A visualization with controls writes
them in `layouts/_partials/viz/controls/<name>.html`, with the classes of
`assets/css/main.css` (`viz-control`, `viz-toggle`, `viz-select`,
`viz-button`); the example's partial is the pattern.

A page is static, and its stage shows the still picture, unless the
visualization has a directory `assets/viz/<name>/`. There, `index.js` is its
entry module, which Hugo bundles (`js.Build`) with the libraries of
`package.json`, and `data.json` its data, published under a fingerprinted
name. The module draws on the stage in place of the still, which a reader
without JavaScript keeps, and rewrites the caption and the legend as the view
changes. `assets/viz/lib/` holds what the modules share. `make preview` and
`make build` run `npm ci` when the libraries have changed. The Field Code
network (`field-code`) is the first, and `chambers/VISUALIZATIONS.md` is the
specification for a visualization: how it is drafted in chambers, moved
here, drawn and colored.

`content/visualizations/example/` is a draft that `make preview` shows and
the published site does not: the pattern for a new visualization, and a
specimen of every style for running text.

## Running text

In the body of a page, beyond ordinary Markdown:

- `{{< figure src="map.png" alt="..." caption="..." source="..." />}}` is
  a numbered figure with its caption beside it.
- `{{< table caption="..." total="true" >}}`, a Markdown table, then
  `{{< /table >}}` is a numbered table with its caption above it.
  Align a column of numbers to the right (`---:`).
- `> ` is a block quotation, and `[^1]` a footnote.

## Design

The design is in issue #511. `assets/css/main.css` begins with its tokens:
the colors, the three IBM Plex faces and the measures. In short:

- The serif is for headings and ledes, never below 17 pixels. The sans is for
  running text and controls. The mono is for labels, dates and identifiers
  (DOIs, ORCIDs; give a bare address the class `doi`).
- Every page is built of one unit, a row with a margin column for labels,
  dates and side-notes and a main column for the content (`.row`, `.margin`,
  `.main`). The margin column wraps above the main one on a narrow screen.
- Plum is the one accent. There are no shadows; rules and white space
  separate things. Corners are square, except the citation panel and controls.
- A visualization's categories keep the colors of the registry in
  `chambers/VISUALIZATIONS.md`.

## Assets

Stylesheets, fonts and the site's own images are in `assets/` and go through
Hugo's pipeline, so each is published under a fingerprinted name and a
browser can cache it for good. The fonts are IBM's own files
(`assets/fonts/`, SIL Open Font License), named in `assets/css/fonts.css`.
`static/docs/` holds the papers and recordings that citations and the feed
link to, whose addresses must not change.
