// The shared look and feel of the public visualizations (VISUALIZATIONS.md):
// the typefaces, the colours of the page and of the chart's furniture, the
// colours fixed for categories (the colour registry), the type sizes, the
// stylesheet for a visualization's anatomy, and the number formats. Every
// chart module imports from here and nothing else sets a font, a size or a
// colour, so the charts look the same in chambers and on the website.
//
// The look is the website's design (issue 511): the values here are the
// tokens of website/assets/css/main.css, and must change with them. The
// module is kept in two places, chambers/static/viz/ and
// website/assets/viz/lib/, because neither build can read the other's tree;
// the two copies must be identical, and a test in chambers fails when they
// are not. Dark mode is not built yet; the colours are here so it can be.

// Typefaces. IBM Plex Sans is for text, controls and everything in a chart;
// Plex Serif for a title; Plex Mono for the small capital labels of controls
// and table headings. Numbers are set in the sans with tabular figures, so
// that they align. Chambers loads the faces from Google Fonts; the website
// serves its own copies.
export const fonts = {
  sans: "'IBM Plex Sans', system-ui, sans-serif",
  serif: "'IBM Plex Serif', Georgia, serif",
  mono: "'IBM Plex Mono', ui-monospace, monospace",
};

const FONTS_URL =
  "https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@500;600&family=IBM+Plex+Sans:ital,wght@0,400;0,500;0,600;1,400&family=IBM+Plex+Serif:wght@400;600&display=swap";

// The colour registry (VISUALIZATIONS.md): the colours fixed for categories.
//
// A state is coloured by its region (census.js), each of the nine groups
// with one colour of observable10, the two Northeast groups the scheme's two
// blues. The federal courts and the United Kingdom, outside the regions and
// often the longest bars, take the scheme's two most vivid colours, yellow
// and red-orange; the territories, seldom present, the grey. A chart that
// sets New York apart from the Mid-Atlantic, as the Field Code network does,
// gives it the Field code's red, since the Field codes are New York's.
export const groupColors = {
  "new-york": "#e41a1c", // schemeSet1 red, the Field code's (borrowingColors)
  "new-england": "#4269d0", // observable10 blue
  "mid-atlantic": "#97bbf5", // observable10 light blue
  midwest: "#3ca951", // observable10 green
  south: "#9c6b4e", // observable10 brown
  "mountain-west": "#a463f2", // observable10 purple
  "pacific-west": "#6cc5b0", // observable10 teal
  federal: "#efb118", // observable10 yellow
  uk: "#ff725c", // observable10 red-orange
  territories: "#9498a0", // observable10 grey
};

// The codes of the Field Code network (field-code.js) are coloured by their
// distance, along the borrowings, from a draft of New York's Field Code, in
// the colours the article's figure 5 used, ColorBrewer's Set1 (d3.schemeSet1):
// red for the Field codes, blue for the codes that borrowed from one directly,
// green for those that borrowed through another code, purple for those that
// took nothing from one. In legend order.
export const borrowingColors = {
  "Field code": "#e41a1c",
  "Original borrower": "#377eb8",
  "Subsequent borrower": "#4daf4a",
  "Did not borrow": "#984ea3",
};

// The jurisdiction of a cited case when a chart splits citations only into
// American, English and unknown, as the Stephen on Pleading chart
// (stephen.js) does. The United Kingdom keeps its red-orange; the United
// States, whole, takes observable10's first blue, New England's, since a chart
// that shows the country whole does not show its regions; a case whose
// jurisdiction is unknown takes the grey of the territories, which such a
// chart does not show either. In legend and stacking order.
export const citedColors = {
  US: "#4269d0", // observable10 blue (groupColors["new-england"])
  UK: "#ff725c", // observable10 red-orange (groupColors.uk)
  Unknown: "#9498a0", // observable10 grey (groupColors.territories)
};

// The colours of the page and of a chart's furniture, by the names of the
// website's tokens. Text on a chart is `muted` on its axes and `ink` where a
// value is labelled; the baseline is `ink` and the gridlines `line`; a
// control's border is `controlBorder`; the accent is the plum of the links,
// which is not fixed for any category.
export const colors = {
  ink: "#1c1917", // headings, labelled values, the baseline
  text: "#44403c", // running text, captions, legends
  muted: "#57534e", // axis text, labels, sources
  line: "#d6d3d1", // gridlines, rules
  lineSoft: "#e7e5e4", // rules between rows
  panel: "#f5f5f4",
  controlBorder: "#78716c", // buttons, selects, tooltips
  surface: "#ffffff",
  accent: "#6b1f7a",
  accentHover: "#4a1256",
  accentTint: "#ede1ef", // the selected side of a toggle
};

// The design's own palette, for a chart whose categories are not in the
// registry: categories take these four in this order, and a sequence takes
// tints of the first, light to dark.
export const categorical = ["#7b2a8c", "#c2681b", "#0e9aa0", "#9a8419"];

// Type sizes in pixels. On a chart, axis text and labels are 12; the label
// of a node in a network is larger, since it is the mark itself. Around it,
// the legend, the caption and a tooltip are 13, a control 14, and text 15.
export const sizes = {
  title: 32,
  subtitle: 15,
  body: 15,
  control: 14,
  axis: 12,
  label: 12,
  node: 14, // a node's label in a network, centred on its dot
  note: 13,
  caps: 12, // the small capitals of a control's label or a table heading
};

// plotStyle is the style option of every Plot.plot call, so the SVG carries
// its typography inline and an export looks like the screen. The colour is
// that of the axis text; a mark that labels a value sets `ink` itself.
export const plotStyle = {
  fontFamily: fonts.sans,
  fontSize: `${sizes.axis}px`,
  fontVariantNumeric: "tabular-nums",
  color: colors.muted,
  background: "transparent",
  overflow: "visible",
};

// The furniture of a Plot chart, so that every chart draws it the same way:
// `baseline` is the options of the rule at zero, `grid` those of a grid mark
// (Plot.gridX, Plot.gridY) in place of an axis's `grid: true`, `valueLabel`
// those of a text mark that labels a value, and `tip` those of Plot.tip.
export const plotMarks = {
  baseline: { stroke: colors.ink, strokeWidth: 1 },
  grid: { stroke: colors.line, strokeOpacity: 1, strokeWidth: 1 },
  valueLabel: { fill: colors.ink, fontFamily: fonts.sans, fontSize: sizes.label, fontWeight: 600, fontVariant: "tabular-nums" },
  tip: { fontFamily: fonts.sans, fontSize: sizes.label, fill: colors.surface, stroke: colors.controlBorder, textPadding: 9 },
};

// The small capitals of a control's label and of a table heading.
const CAPS = `font-family: ${fonts.mono}; font-size: ${sizes.caps}px; font-weight: 600; line-height: 1.3; letter-spacing: 0.1em; text-transform: uppercase; color: ${colors.muted};`;

// The stylesheet, in two parts. PAGE_CSS is the anatomy of a visualization:
// title, subtitle, chart, caption (a subtitle set below the chart), source,
// citation and notes, the controls above the chart, the legend, and the
// two-handled year slider. CHART_CSS is what a chart module draws for itself:
// the network, the tooltip and its tables, and the table of the data.
// Chambers uses both. The website lays out and styles the page itself
// (website/assets/css/main.css, which PAGE_CSS follows), so it takes only
// CHART_CSS. Both parts are scoped to .viz so they never touch the page
// around a visualization. There are no shadows and, but for the controls, no
// rounded corners: rules and white space separate things.
const PAGE_CSS = `
.viz { font-family: ${fonts.sans}; color: ${colors.text}; }
.viz .viz-title { font-family: ${fonts.serif}; font-size: ${sizes.title}px; font-weight: 600; line-height: 1.15; color: ${colors.ink}; margin: 0 0 0.5rem; letter-spacing: -0.01em; }
.viz .viz-subtitle { font-size: ${sizes.subtitle}px; font-weight: 400; line-height: 1.6; margin: 0 0 1rem; max-width: 44em; }
.viz .viz-draft { ${CAPS} margin: 0 0 6px; }
.viz .viz-panel-title { font-family: ${fonts.serif}; font-size: 19px; font-weight: 600; line-height: 1.3; color: ${colors.ink}; margin: 1.5rem 0 0.5rem; }
.viz .viz-subtitle .viz-num { font-variant-numeric: tabular-nums; }
.viz .viz-caption { font-size: ${sizes.note}px; font-weight: 400; line-height: 1.45; margin: 1rem 0 0; max-width: 54em; }
.viz .viz-cite { font-size: ${sizes.note}px; color: ${colors.muted}; line-height: 1.45; margin: 0.25rem 0 0; max-width: 54em; }
.viz .viz-source, .viz .viz-notes { font-size: ${sizes.note}px; color: ${colors.muted}; line-height: 1.45; margin: 0; max-width: 54em; }
.viz .viz-source { margin-top: 0.75rem; }
.viz .viz-notes { margin-top: 0.25rem; }
.viz a { color: ${colors.accent}; text-underline-offset: 0.18em; }
.viz a:hover { color: ${colors.accentHover}; }
.viz .viz-controls { display: flex; flex-wrap: wrap; gap: 12px 28px; align-items: center; margin: 0 0 12px; }
.viz .viz-control { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px; margin: 0; padding: 0; border: 0; min-width: 0; }
.viz .viz-control > label, .viz .viz-control > legend, .viz .viz-control > .viz-label { ${CAPS} padding: 0; margin: 0; white-space: nowrap; float: none; width: auto; }
.viz .viz-button, .viz .viz-select, .viz .viz-toggle label { min-height: 44px; padding: 0 14px; background: ${colors.surface}; color: ${colors.ink}; font-family: ${fonts.sans}; font-size: ${sizes.control}px; line-height: 1.2; cursor: pointer; }
.viz .viz-button, .viz .viz-toggle label { font-weight: 600; }
.viz .viz-button, .viz .viz-select { border: 1px solid ${colors.controlBorder}; border-radius: 6px; }
.viz .viz-button:hover, .viz .viz-select:hover { border-color: ${colors.ink}; }
.viz .viz-button:focus-visible, .viz .viz-select:focus-visible { outline: 2px solid ${colors.accent}; outline-offset: 2px; }
.viz .viz-select { font-weight: 400; max-width: 100%; }
.viz .viz-toggle { display: inline-flex; flex-wrap: wrap; border: 1px solid ${colors.controlBorder}; border-radius: 6px; overflow: hidden; }
.viz .viz-toggle input { position: absolute; opacity: 0; width: 1px; height: 1px; margin: 0; }
.viz .viz-toggle label { display: inline-flex; align-items: center; justify-content: center; flex: 1 0 auto; margin: 0; box-shadow: -1px 0 0 ${colors.controlBorder}, 0 -1px 0 ${colors.controlBorder}; }
.viz .viz-toggle input:checked + label { background: ${colors.accentTint}; color: ${colors.accentHover}; }
.viz .viz-toggle input:focus-visible + label { outline: 2px solid ${colors.accent}; outline-offset: -3px; }
.viz .viz-range { position: relative; width: 16rem; height: 44px; }
.viz .viz-range input[type=range] { position: absolute; left: 0; top: 0; width: 100%; height: 44px; margin: 0; background: none; pointer-events: none; -webkit-appearance: none; appearance: none; }
.viz .viz-range input[type=range]::-webkit-slider-runnable-track { height: 4px; background: transparent; }
.viz .viz-range input[type=range]::-moz-range-track { height: 4px; background: transparent; }
.viz .viz-range input[type=range]::-webkit-slider-thumb { -webkit-appearance: none; appearance: none; pointer-events: auto; width: 18px; height: 18px; margin-top: -7px; border-radius: 50%; background: ${colors.surface}; border: 2px solid ${colors.accent}; cursor: pointer; }
.viz .viz-range input[type=range]::-moz-range-thumb { pointer-events: auto; width: 14px; height: 14px; border-radius: 50%; background: ${colors.surface}; border: 2px solid ${colors.accent}; cursor: pointer; }
.viz .viz-range input[type=range]:focus-visible { outline: none; }
.viz .viz-range input[type=range]:focus-visible::-webkit-slider-thumb { outline: 2px solid ${colors.accent}; outline-offset: 2px; }
.viz .viz-range input[type=range]:focus-visible::-moz-range-thumb { outline: 2px solid ${colors.accent}; outline-offset: 2px; }
.viz .viz-range .viz-range-track { position: absolute; left: 0; right: 0; top: calc(50% - 2px); height: 4px; background: ${colors.line}; }
.viz .viz-range .viz-range-fill { position: absolute; top: calc(50% - 2px); height: 4px; background: ${colors.accent}; }
.viz .viz-years { font-size: ${sizes.control}px; font-weight: 600; font-variant-numeric: tabular-nums; color: ${colors.ink}; min-width: 6.5em; }
.viz .viz-chart { position: relative; }
.viz .viz-message { color: ${colors.muted}; font-size: ${sizes.control}px; padding: 2rem 0; }
.viz .viz-legend { display: flex; flex-wrap: wrap; gap: 4px 22px; font-size: ${sizes.note}px; line-height: 1.5; color: ${colors.text}; margin: 0 0 12px; }
.viz .viz-swatch { display: inline-flex; align-items: center; gap: 7px; }
.viz .viz-swatch-dot { display: inline-block; flex: none; width: 12px; height: 12px; border-radius: 50%; }
.viz details.viz-data { font-size: ${sizes.note}px; color: ${colors.muted}; margin-top: 1rem; }
.viz details.viz-data summary { cursor: pointer; }
.viz .visually-hidden { position: absolute !important; width: 1px !important; height: 1px !important; padding: 0 !important; margin: -1px !important; overflow: hidden !important; clip: rect(0, 0, 0, 0) !important; white-space: nowrap !important; border: 0 !important; }
@media (prefers-reduced-motion: no-preference) {
  .viz .viz-range .viz-range-fill { transition: left 80ms linear, width 80ms linear; }
}
`;

const CHART_CSS = `
.viz .viz-num, .viz .tabular { font-variant-numeric: tabular-nums; }
.viz .viz-chart svg { display: block; }
.viz .viz-chart figure { margin: 0; }
.viz .viz-chart [aria-label=tip] path { filter: none; }
.viz .viz-network-wrap { position: absolute; inset: 0; overflow: hidden; }
.viz .viz-network { display: block; width: 100%; height: 100%; touch-action: none; cursor: grab; }
.viz .viz-network.grabbing, .viz .viz-network.grabbing .node { cursor: grabbing; }
.viz .viz-network .node { cursor: pointer; outline: none; }
.viz .viz-network .node:focus-visible circle { stroke: ${colors.accent}; stroke-width: 3px; }
.viz .viz-tooltip { position: absolute; z-index: 2; pointer-events: none; max-width: 26rem; padding: 10px 12px; background: ${colors.surface}; border: 1px solid ${colors.controlBorder}; font-family: ${fonts.sans}; font-size: ${sizes.note}px; line-height: 1.45; color: ${colors.text}; overflow: hidden; }
.viz .viz-tooltip[hidden] { display: none; }
.viz .viz-tooltip .viz-tip-title { font-weight: 600; color: ${colors.ink}; }
.viz .viz-tooltip .viz-tip-muted { color: ${colors.muted}; font-weight: 400; }
.viz .viz-tip-tables { display: flex; gap: 18px; align-items: flex-start; margin-top: 8px; }
.viz .viz-tip-tables table { border-collapse: collapse; font-size: ${sizes.label}px; line-height: 1.5; font-variant-numeric: tabular-nums; }
.viz .viz-tip-tables caption { caption-side: top; text-align: left; font-weight: 600; color: ${colors.ink}; white-space: nowrap; padding: 0 0 2px; }
.viz .viz-tip-tables th, .viz .viz-tip-tables td { padding: 0 10px 0 0; text-align: left; white-space: nowrap; vertical-align: baseline; }
.viz .viz-tip-tables th:last-child, .viz .viz-tip-tables td:last-child { padding-right: 0; }
.viz .viz-tip-tables th { ${CAPS} font-size: 10px; padding-bottom: 2px; border-bottom: 1px solid ${colors.ink}; }
.viz .viz-tip-tables th.num, .viz .viz-tip-tables td.num { text-align: right; }
.viz .viz-tip-tables tr.viz-tip-faint td { color: ${colors.muted}; }
.viz .viz-tip-tables td.viz-tip-none { color: ${colors.muted}; font-style: italic; }
.viz .viz-table { font-size: ${sizes.control}px; line-height: 1.55; border-collapse: collapse; margin-top: 0.5rem; font-variant-numeric: tabular-nums; }
.viz .viz-table th, .viz .viz-table td { padding: 6px 18px 6px 0; text-align: left; vertical-align: top; border-bottom: 1px solid ${colors.line}; }
.viz .viz-table th { ${CAPS} border-bottom: 1px solid ${colors.ink}; vertical-align: bottom; }
.viz .viz-table td.num, .viz .viz-table th.num { text-align: right; }
`;

// ensureStyles loads the typefaces and the stylesheet once per page. A page
// that has its own layout and serves its own typefaces, as the website does,
// passes `page: false` and `webfonts: false`, and gets only the chart's part
// of the stylesheet.
export function ensureStyles({ page = true, webfonts = true } = {}) {
  if (webfonts && !document.getElementById("viz-fonts")) {
    const link = document.createElement("link");
    link.id = "viz-fonts";
    link.rel = "stylesheet";
    link.href = FONTS_URL;
    document.head.appendChild(link);
  }
  if (!document.getElementById("viz-style")) {
    const style = document.createElement("style");
    style.id = "viz-style";
    style.textContent = page ? PAGE_CSS + CHART_CSS : CHART_CSS;
    document.head.appendChild(style);
  }
}

// Number formats: thousands separated, and a percentage of a whole.
const numberFormat = new Intl.NumberFormat("en-US");
export const fmt = (n) => numberFormat.format(n);
export const pct = (part, whole) => {
  if (!(whole > 0)) return "\u2014";
  const p = (100 * part) / whole;
  return p > 0 && p < 0.5 ? "<1%" : `${Math.round(p)}%`;
};

// reducedMotion is whether the reader asked for no animation.
export const reducedMotion = () =>
  window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
