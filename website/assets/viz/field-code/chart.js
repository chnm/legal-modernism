// The migration of the Field Code (issue #117): figure 5 of Kellen Funk and
// Lincoln A. Mullen, "The Spine of American Law: Digital Text Analysis and
// U.S. Legal Practice," American Historical Review 123, no. 1 (2018), as an
// interactive network. Each node is a code or statute of civil procedure in
// the article's figure, each arrow a borrowing: it runs from the code
// borrowed from to the code that borrowed, as wide as the sections it carried.
// A code is colored by its distance, along the arrows, from one of the seven
// drafts of New York's Field Code, or, at the reader's choice, by the region
// of its jurisdiction. The nodes and their labels stand where the published
// figure placed them, with the project's small adjustments.
//
// The module takes data and options and returns nodes; it reads nothing from
// the page (index.js is the page's side). `graph` joins the two arrays of
// data.json once; `summarize` reduces the graph to what the chart shows under
// the options (the code or the state traced, the coloring) and the words for
// the title and the caption; `network` draws the figure and returns a
// controller the page calls as the summary changes; `legend` returns the
// swatches; `table` lays the codes out for a screen reader or a sceptic. This
// is D3 rather than Plot because Plot draws no network (VISUALIZATIONS.md).

import { extent, max } from "d3-array";
import { drag as d3drag } from "d3-drag";
import { scaleSqrt } from "d3-scale";
import { select } from "d3-selection";
import "d3-transition"; // adds selection.transition, for the zoom buttons' glide
import { zoom as d3zoom, zoomIdentity } from "d3-zoom";
import { colors, borrowingColors, groupColors, fonts, sizes, fmt, pct, reducedMotion } from "../lib/style.js";
import { GROUPS, groupOf } from "../lib/census.js";

// The four categories, in legend order, and their names.
export const CATEGORIES = Object.keys(borrowingColors);
const FIELD = "Field code";
const ORIGINAL = "Original borrower";
const SUBSEQUENT = "Subsequent borrower";
const NONE = "Did not borrow";

// The regions a code can be colored by instead: the groups of census.js, the
// Census Bureau's regions and divisions as the project's other charts use
// them, with New York set apart from the Mid-Atlantic in the Field code's red,
// since the Field codes are New York's, and first in the legend; the United
// Kingdom, with its one statute, comes last.
const NEW_YORK = { key: "new-york", name: "New York", census: "Northeast" };
export const REGIONS = [NEW_YORK, ...GROUPS];
const regionOf = (d) => (d.state === "NY" ? NEW_YORK : groupOf(d.jurisdiction_slug));

// fillOf is a code's color under a coloring: by its distance from a Field
// code (the figure's), or by its region.
const fillOf = (d, color) => (color === "region" ? groupColors[d.region.key] : borrowingColors[d.category]);

// graph joins the codes and the borrowings into the nodes and links of the
// network, once. The links are the borrowings the figure draws; a link's
// `source` is the code borrowed from and its `target` the borrower, the way
// the arrow runs. Each node gets its `sources` (the links to the codes it
// borrowed from, largest first), its `borrowers` (the links from the codes
// that borrowed from it, earliest first), its `path`, the shortest chain of
// codes from it to a Field code, which the caption recites, and for its
// tooltip its account: `allSources` and `allBorrowers`, every borrowing the
// data holds that touches it, drawn or not, with codes the figure leaves out,
// largest first (the tooltip lists those of TIP_LEAST sections or more). The
// graph also groups the codes by state (`states`, `byState`), for the trace
// of a state's codes.
export function graph(codes, borrowings) {
  const nodes = codes.map((c) => ({ ...c, name: `${c.jurisdiction} ${c.year}`, sources: [], borrowers: [], allSources: [], allBorrowers: [] }));
  for (const n of nodes) n.region = regionOf(n);
  const byCode = new Map(nodes.map((n) => [n.code, n]));
  const links = [];
  for (const b of borrowings) {
    const source = byCode.get(b.borrowed_from);
    const target = byCode.get(b.borrower);
    if (target) target.allSources.push({ code: b.borrowed_from, sections: b.sections_borrowed, share: b.share_of_sections, in_figure: b.in_figure, known: !!source });
    if (source) source.allBorrowers.push({ code: b.borrower, sections: b.sections_borrowed, share: b.share_of_sections, in_figure: b.in_figure, known: !!target });
    if (!b.in_figure || !source || !target) continue;
    const link = { ...b, source, target };
    links.push(link);
    target.sources.push(link);
    source.borrowers.push(link);
  }
  const bySections = (a, b) => b.sections - a.sections || a.code.localeCompare(b.code);
  for (const n of nodes) {
    n.sources.sort((a, b) => b.sections_borrowed - a.sections_borrowed || a.source.code.localeCompare(b.source.code));
    n.borrowers.sort((a, b) => a.target.year - b.target.year || a.target.code.localeCompare(b.target.code));
    n.allSources.sort(bySections);
    n.allBorrowers.sort(bySections);
    n.path = pathToFieldCode(n);
  }
  // The states: the codes that share a label's prefix, earliest first, under
  // the name of the latest of them, so that the codes of Dakota Territory
  // stand with the state whose prefix the figure gave them.
  const byState = new Map();
  for (const n of [...nodes].sort((a, b) => a.year - b.year || a.code.localeCompare(b.code))) {
    if (!byState.has(n.state)) byState.set(n.state, { state: n.state, name: n.jurisdiction, codes: [] });
    const s = byState.get(n.state);
    s.codes.push(n);
    s.name = n.jurisdiction;
  }
  return {
    nodes,
    links,
    byCode,
    byState,
    states: [...byState.values()].sort((a, b) => a.name.localeCompare(b.name)),
    years: extent(nodes, (n) => n.year),
    maxSections: max(links, (l) => l.sections_borrowed) || 1,
  };
}

// pathToFieldCode is the shortest chain of codes from a node to a Field code,
// following each borrowing to its source: the node first, the Field code
// last, or null when no chain reaches one. A Field code's path is itself.
function pathToFieldCode(start) {
  const parent = new Map([[start, null]]);
  const queue = [start];
  while (queue.length) {
    const n = queue.shift();
    if (n.category === FIELD) {
      const path = [];
      for (let p = n; p; p = parent.get(p)) path.push(p);
      return path.reverse();
    }
    for (const l of n.sources) {
      if (!parent.has(l.source)) {
        parent.set(l.source, n);
        queue.push(l.source);
      }
    }
  }
  return null;
}

// summarize reduces the graph to what the chart shows under the options:
// `code`, the code whose line of descent is traced, or else `state`, the
// prefix of a state all of whose codes are traced, or neither; and `color`,
// "distance" (from a Field code, the figure's coloring) or "region". It
// returns the counts by category, the regions present, the selection
// (`selected`, the one code, or `state`, the state; `roots`, the codes
// traced), their lineage, and the words for the title and the caption.
export function summarize(g, options = {}) {
  const counts = { total: g.nodes.length };
  for (const c of CATEGORIES) counts[c] = 0;
  for (const n of g.nodes) counts[n.category]++;
  const selected = options.code ? g.byCode.get(options.code) || null : null;
  const state = !selected && options.state ? g.byState.get(options.state) || null : null;
  const roots = new Set(selected ? [selected] : state ? state.codes : []);
  const summary = {
    graph: g, counts, selected, state, roots,
    color: options.color === "region" ? "region" : "distance",
    regions: REGIONS.filter((r) => g.nodes.some((n) => n.region === r)),
    lineage: roots.size ? lineage(roots) : null,
    title: "The migration of the Field Code",
  };
  summary.caption = caption(summary);
  return summary;
}

// lineage is the line of descent of one code or of several (a state's): the
// ancestors (the codes they borrowed from, and theirs, and so on), the
// descendants (the codes that borrowed from them, and from those), and the
// links among them that carry text toward a root or away from one. Two codes
// of a state that do not derive from each other, like Arizona's, show as the
// two sides of a fork.
function lineage(roots) {
  const ancestors = new Set();
  const up = [...roots];
  while (up.length) {
    const n = up.pop();
    for (const l of n.sources) {
      if (!ancestors.has(l.source)) { ancestors.add(l.source); up.push(l.source); }
    }
  }
  const descendants = new Set();
  const down = [...roots];
  while (down.length) {
    const n = down.pop();
    for (const l of n.borrowers) {
      if (!descendants.has(l.target)) { descendants.add(l.target); down.push(l.target); }
    }
  }
  const nodes = new Set([...roots, ...ancestors, ...descendants]);
  const links = new Set();
  for (const n of nodes) {
    for (const l of n.sources) {
      const towardRoot = (roots.has(n) || ancestors.has(n)) && (roots.has(l.source) || ancestors.has(l.source));
      const fromRoot = descendants.has(n) && (roots.has(l.source) || descendants.has(l.source));
      if (towardRoot || fromRoot) links.add(l);
    }
  }
  return { roots, ancestors, descendants, nodes, links };
}

const num = (x) => `<span class="viz-num">${fmt(x)}</span>`;
const plural = (k, word) => `${fmt(k)} ${word}${k === 1 ? "" : "s"}`;

// list joins words as prose: a; a and b; a, b and c.
function list(items) {
  if (items.length <= 1) return items.join("");
  return `${items.slice(0, -1).join(", ")} and ${items[items.length - 1]}`;
}

function caption(s) {
  if (s.selected) return describe(s);
  if (s.state) return describeState(s);
  const { counts, graph: g } = s;
  return `Of the ${num(counts.total)} codes and statutes of civil procedure enacted between ${g.years[0]} and ${g.years[1]}, ${num(counts[FIELD])} are the drafts of New York's Field Code, ${num(counts[ORIGINAL])} borrowed from one directly and ${num(counts[SUBSEQUENT])} more through another code; ${num(counts[NONE])} took nothing from one.`;
}

// describe says where the selected code stands: its place in the line of
// descent, what it took and from whom, and who took from it.
function describe(s) {
  const d = s.selected;
  const parts = [];
  switch (d.category) {
    case FIELD:
      parts.push(`${d.name} (${d.code}) is one of the seven drafts of New York's Field Code.`);
      break;
    case ORIGINAL:
      parts.push(`${d.name} (${d.code}) borrowed directly from a draft of the Field Code.`);
      break;
    case SUBSEQUENT: {
      const root = d.path[d.path.length - 1];
      const via = d.path.slice(1, -1).map((p) => p.name);
      parts.push(`${d.name} (${d.code}) descends from ${root.name} by way of ${list(via)}.`);
      break;
    }
    default:
      parts.push(`${d.name} (${d.code}) took nothing from a draft of the Field Code, directly or indirectly.`);
  }

  if (d.sources.length) {
    const clauses = d.sources.map((l, i) =>
      `${num(l.sections_borrowed)}${i === 0 ? ` of its ${num(d.sections)} sections` : ""} (${pct(l.sections_borrowed, d.sections)}) from ${l.source.name}`);
    parts.push(`It took ${list(clauses)}.`);
  } else {
    parts.push("It has no source among the codes of the figure.");
  }

  const borrowers = d.borrowers;
  const further = s.lineage.descendants.size - borrowers.length;
  if (borrowers.length === 0) {
    parts.push("No later code borrowed from it.");
  } else if (borrowers.length === 1) {
    const more = further > 0 ? `, and ${plural(further, "more code")} descend${further === 1 ? "s" : ""} from it through that one` : "";
    parts.push(`One later code borrowed from it, ${borrowers[0].target.name}${more}.`);
  } else {
    const first = borrowers[0].target.name;
    const last = borrowers[borrowers.length - 1].target.name;
    const more = further > 0 ? `, and ${plural(further, "more code")} descend${further === 1 ? "s" : ""} from it through them` : "";
    parts.push(`${num(borrowers.length)} later codes borrowed from it, from ${first} to ${last}${more}.`);
  }
  return parts.join(" ");
}

// STATE_DETAIL is the most codes a state can have and still have the source
// of each named in the caption; a state with more gets the count alone.
const STATE_DETAIL = 4;

// The categories as the caption counts them, one and several, and as it
// names the standing of a state's only code.
const KIND = {
  [FIELD]: ["draft of the Field Code", "drafts of the Field Code"],
  [ORIGINAL]: ["original borrower", "original borrowers"],
  [SUBSEQUENT]: ["subsequent borrower", "subsequent borrowers"],
  [NONE]: ["code that did not borrow from the Field Code", "codes that did not borrow from the Field Code"],
};
const ONE_OF = {
  [FIELD]: "a draft of the Field Code",
  [ORIGINAL]: "an original borrower",
  [SUBSEQUENT]: "a subsequent borrower",
  [NONE]: "which did not borrow from the Field Code",
};

// describeState says where a state's codes stand: how many the figure has
// and of what kind, what each drew on most, and how many codes of other
// states descend from them.
function describeState(s) {
  const { codes } = s.state;
  const name = /^(United|District)/.test(s.state.name) ? `The ${s.state.name}` : s.state.name;
  const parts = [];
  const kinds = CATEGORIES.map((c) => [c, codes.filter((d) => d.category === c).length]).filter(([, k]) => k > 0);
  if (codes.length === 1) {
    parts.push(`${name} has one code in the figure, ${codes[0].name} (${codes[0].code}), ${ONE_OF[codes[0].category]}.`);
  } else {
    parts.push(`${name} has ${num(codes.length)} codes in the figure, enacted between ${codes[0].year} and ${codes[codes.length - 1].year}: ${list(kinds.map(([c, k]) => `${fmt(k)} ${k === 1 ? KIND[c][0] : KIND[c][1]}`))}.`);
  }
  if (codes.length <= STATE_DETAIL) {
    const clauses = codes.map((d) => {
      const who = codes.length === 1 ? "It" : d.name;
      return d.sources.length
        ? `${who} drew most on ${d.sources[0].source.name} (${num(d.sources[0].sections_borrowed)} sections)`
        : `${who} has no source in the figure`;
    });
    parts.push(`${clauses.join("; ")}.`);
  }
  const abroad = [...s.lineage.descendants].filter((d) => d.state !== s.state.state).length;
  parts.push(abroad
    ? `${abroad === 1 ? "One code of another jurisdiction descends" : `${num(abroad)} codes of other jurisdictions descend`} from ${codes.length === 1 ? "it" : "them"}.`
    : `No code of another jurisdiction descends from ${codes.length === 1 ? "it" : "them"}.`);
  return parts.join(" ");
}

const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

// Chart geometry and colors. The figure's panel was 1246 by 767 units, and
// the positions are fractions of it; the layout keeps those units, so a node
// is a 9-unit dot with its 14px label on it, or beside it where the figure's
// authors moved it. The edge grey is the muted ink of the shared palette; an
// emphasised edge takes the ink itself.
const FIGURE_W = 1246;
const FIGURE_H = 767;
const RADIUS = 9;
const LABEL_HALF_W = 32; // half a label's width, with a little room
const LABEL_H = 12; // half its height
const MIN_SCALE = 0.75; // the frame never shrinks the figure below this: labels must stay legible
const FIT_MARGIN = 0.95; // the figure fills this much of the frame, so it does not press against the edges
const FIT_PAD = 8; // and keeps this many pixels from them besides
const EDGE = colors.muted;
const EDGE_OPACITY = 0.5;
const FADE_NODE = 0.2;
const FADE_LINK = 0.06;

// layout places every node where the data's layout puts it (the published
// figure's position with the project's small adjustments; the figure's own
// position where the data has no layout), with its label where the figure's
// authors nudged it (`lx`, `ly`, offsets from the node, zero for a label
// centred on it). A code with no position at all, which the data should not
// hold, sits at the figure's centre.
function layout(g) {
  for (const n of g.nodes) {
    n.x = (n.layout_x ?? n.figure_x ?? 0.5) * FIGURE_W;
    n.y = (n.layout_y ?? n.figure_y ?? 0.5) * FIGURE_H;
    const lx = n.layout_label_x ?? n.figure_label_x;
    const ly = n.layout_label_y ?? n.figure_label_y;
    n.lx = lx != null ? lx * FIGURE_W - n.x : 0;
    n.ly = ly != null ? ly * FIGURE_H - n.y : 0;
  }
}

// legend returns the swatches of the summary's coloring, the four categories
// or the regions present, for the page to set above the chart as Plot sets
// its legends.
export function legend(summary) {
  const entries = summary && summary.color === "region"
    ? summary.regions.map((r) => [r.name, groupColors[r.key]])
    : CATEGORIES.map((c) => [c, borrowingColors[c]]);
  const div = document.createElement("div");
  div.className = "viz-legend";
  div.setAttribute("aria-label", "Legend");
  for (const [name, color] of entries) {
    const item = document.createElement("span");
    item.className = "viz-swatch";
    const dot = document.createElement("span");
    dot.className = "viz-swatch-dot";
    dot.style.background = color;
    item.append(dot, name);
    div.appendChild(item);
  }
  return div;
}

// network draws the figure at the given size and returns a controller:
// `node`, the element to put on the page; `update(summary)`, which colors
// the codes as the summary says and traces the lineage of the code or the
// state selected;
// `resize(width, height)`; `fit()`, which frames the figure; `zoomBy(k)`,
// which zooms about the centre; `reveal(code)`, which pans to a code outside
// the frame; and `heightAt(width)`, the height the framed figure fills.
// `onSelect(code | null)` is called when the reader
// clicks a node, presses Enter or Space on one, presses Escape, or clicks the
// background. The figure pans by dragging its background and zooms by the
// page's buttons, or by pinching on a touch screen; the mouse wheel is left
// to the page, so that scrolling over the figure scrolls the page. A dragged
// node moves alone; nothing else animates but the zoom buttons' short glide.
export function network(g, { width, height, onSelect = () => {} }) {
  const { nodes, links } = g;
  const widthScale = scaleSqrt().domain([1, g.maxSections]).range([1, 2.5]);
  layout(g);

  const wrapper = document.createElement("div");
  wrapper.className = "viz-network-wrap";
  const svg = select(wrapper).append("svg")
    .attr("class", "viz-network")
    .attr("role", "group")
    .attr("aria-labelledby", "fc-title")
    .attr("aria-describedby", "fc-desc")
    .attr("font-family", fonts.sans)
    .attr("font-size", sizes.node);
  const titleEl = svg.append("title").attr("id", "fc-title");
  const descEl = svg.append("desc").attr("id", "fc-desc");

  const defs = svg.append("defs");
  const marker = (id, fill) => defs.append("marker")
    .attr("id", id).attr("viewBox", "0 -3 10 6").attr("refX", 10).attr("refY", 0)
    .attr("markerWidth", 10).attr("markerHeight", 6).attr("markerUnits", "userSpaceOnUse").attr("orient", "auto")
    .append("path").attr("d", "M0,-3L10,0L0,3Z").attr("fill", fill);
  marker("fc-arrow", EDGE);
  marker("fc-arrow-hi", colors.ink);

  const background = svg.append("rect").attr("fill", "transparent").on("click", () => onSelect(null));
  const view = svg.append("g");

  const link = view.append("g").attr("fill", "none").selectAll("line").data(links).join("line")
    .attr("stroke", EDGE)
    .attr("stroke-width", (d) => widthScale(d.sections_borrowed))
    .attr("marker-end", "url(#fc-arrow)")
    .attr("opacity", EDGE_OPACITY);

  const node = view.append("g").selectAll("g").data(nodes).join("g")
    .attr("class", "node")
    .attr("tabindex", 0)
    .attr("role", "button")
    .attr("aria-label", ariaLabel);
  node.append("circle")
    .attr("r", RADIUS)
    .attr("fill", (d) => fillOf(d, "distance"))
    .attr("stroke", colors.surface)
    .attr("stroke-width", 1);
  node.append("text")
    .text((d) => d.code)
    .attr("x", (d) => d.lx)
    .attr("y", (d) => d.ly)
    .attr("text-anchor", "middle")
    .attr("dy", "0.35em")
    .attr("font-family", fonts.sans)
    .attr("font-size", sizes.node)
    .attr("font-weight", 500)
    .attr("fill", colors.ink)
    .attr("pointer-events", "none")
    .style("font-variant-numeric", "tabular-nums");

  const tip = document.createElement("div");
  tip.className = "viz-tooltip";
  tip.hidden = true;
  wrapper.appendChild(tip);

  let summary = null;
  let hovered = null;
  let transform = zoomIdentity;
  let W = width;
  let H = height;

  // end is where a link's line stops, at the edge of the borrower's circle,
  // so that the arrowhead touches it.
  function end(d) {
    const dx = d.target.x - d.source.x;
    const dy = d.target.y - d.source.y;
    const len = Math.hypot(dx, dy) || 1;
    const k = (len - RADIUS - 1) / len;
    return [d.source.x + dx * k, d.source.y + dy * k];
  }

  function place() {
    link.attr("x1", (d) => d.source.x).attr("y1", (d) => d.source.y)
      .attr("x2", (d) => end(d)[0]).attr("y2", (d) => end(d)[1]);
    node.attr("transform", (d) => `translate(${d.x},${d.y})`);
    if (hovered) positionTip(hovered);
  }

  const zoom = d3zoom()
    .scaleExtent([0.25, 4])
    .filter((ev) => ev.type !== "wheel" && !ev.button)
    .on("zoom", (ev) => {
      transform = ev.transform;
      view.attr("transform", transform);
      if (hovered) positionTip(hovered);
    });
  svg.call(zoom).on("dblclick.zoom", null);

  // zoomBy zooms about the frame's centre by a factor, in a short glide
  // unless the reader asks for reduced motion.
  function zoomBy(k) {
    const target = reducedMotion() ? svg : svg.transition().duration(200);
    target.call(zoom.scaleBy, k);
  }

  // bounds is the box the figure's dots and labels occupy, in layout units.
  function bounds() {
    const [x0, x1] = extent(nodes, (d) => d.x);
    const [y0, y1] = extent(nodes, (d) => d.y);
    return { left: x0 - LABEL_HALF_W, right: x1 + LABEL_HALF_W, top: y0 - LABEL_H, bottom: y1 + LABEL_H };
  }

  // scaleFor is the scale at which the figure is framed in a box: as large
  // as fits, with a margin, but never below MIN_SCALE.
  function scaleFor(w, h) {
    const { left, right, top, bottom } = bounds();
    return Math.max(MIN_SCALE, FIT_MARGIN * Math.min(1.5, (w - 2 * FIT_PAD) / (right - left), (h - 2 * FIT_PAD) / (bottom - top)));
  }

  // heightAt is the height the framed figure fills in a box of the given
  // width, for a page that wants to give the chart no more height than that.
  function heightAt(w) {
    const { top, bottom } = bounds();
    return (scaleFor(w, Infinity) * (bottom - top)) / FIT_MARGIN + 2 * FIT_PAD;
  }

  // fit frames the whole figure, never shrinking it below MIN_SCALE: a
  // figure that overflows the frame and can be panned beats one whose labels
  // cannot be read.
  function fit() {
    const { left, right, top, bottom } = bounds();
    const k = scaleFor(W, H);
    const t = zoomIdentity.translate(W / 2 - (k * (left + right)) / 2, H / 2 - (k * (top + bottom)) / 2).scale(k);
    svg.call(zoom.transform, t);
  }

  // reveal pans to a code if it is outside the frame, keeping the scale.
  function reveal(code) {
    const d = g.byCode.get(code);
    if (!d) return;
    const [x, y] = transform.apply([d.x, d.y]);
    if (x >= 0 && x <= W && y >= 0 && y <= H) return;
    const t = zoomIdentity.translate(W / 2 - transform.k * d.x, H / 2 - transform.k * d.y).scale(transform.k);
    svg.call(zoom.transform, t);
  }

  node.call(d3drag().clickDistance(4)
    .on("start", () => svg.classed("grabbing", true))
    .on("drag", (ev, d) => {
      d.x = ev.x;
      d.y = ev.y;
      place();
    })
    .on("end", () => svg.classed("grabbing", false)));

  const toggle = (d) => onSelect(summary && summary.selected === d ? null : d.code);
  node.on("pointerenter", (ev, d) => hover(d))
    .on("pointerleave", () => hover(null))
    .on("focus", (ev, d) => hover(d))
    .on("blur", () => hover(null))
    .on("click", (ev, d) => { ev.stopPropagation(); toggle(d); })
    .on("keydown", (ev, d) => {
      if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); toggle(d); }
      else if (ev.key === "Escape") onSelect(null);
    });

  // The tooltip follows the hovered or focused code, and goes with it, so
  // that a selection leaves the network in view.
  function showTip(d) {
    tip.innerHTML = tooltip(d);
    tip.hidden = false;
    positionTip(d);
  }

  function hover(d) {
    hovered = d;
    restyle();
    if (d) showTip(d);
    else tip.hidden = true;
  }

  function positionTip(d) {
    const [x, y] = transform.apply([d.x, d.y]);
    tip.style.maxHeight = `${Math.max(120, H - 16)}px`;
    const tw = tip.offsetWidth;
    const th = tip.offsetHeight;
    let left = x + 14;
    let top = y - 12;
    if (left + tw > W - 8) left = x - tw - 14;
    if (top + th > H - 8) top = H - th - 8;
    tip.style.left = `${Math.max(8, left)}px`;
    tip.style.top = `${Math.max(8, top)}px`;
  }

  // restyle applies the summary and the hover: the coloring, the emphasised
  // codes (the lineage of the selection, else the hovered code and its
  // neighbours) with the rest faded, and the ring on each code selected.
  function restyle() {
    const lin = summary ? summary.lineage : null;
    const roots = summary ? summary.roots : new Set();
    const color = summary ? summary.color : "distance";
    let emph = null;
    let emphLinks = null;
    if (lin) {
      emph = new Set(lin.nodes);
      emphLinks = lin.links;
      if (hovered) emph.add(hovered);
    } else if (hovered) {
      emph = new Set([hovered]);
      emphLinks = new Set();
      for (const l of hovered.sources) { emph.add(l.source); emphLinks.add(l); }
      for (const l of hovered.borrowers) { emph.add(l.target); emphLinks.add(l); }
    }
    node.attr("opacity", (d) => (emph && !emph.has(d) ? FADE_NODE : 1))
      .attr("aria-pressed", (d) => (roots.size ? String(roots.has(d)) : null));
    node.select("circle")
      .attr("fill", (d) => fillOf(d, color))
      .attr("stroke", (d) => (roots.has(d) ? colors.ink : colors.surface))
      .attr("stroke-width", (d) => (roots.has(d) ? 3 : 1));
    link.attr("opacity", (d) => (emphLinks ? (emphLinks.has(d) ? 0.9 : FADE_LINK) : EDGE_OPACITY))
      .attr("stroke", (d) => (emphLinks && emphLinks.has(d) ? colors.ink : EDGE))
      .attr("marker-end", (d) => (emphLinks && emphLinks.has(d) ? "url(#fc-arrow-hi)" : "url(#fc-arrow)"));
  }

  function ariaLabel(d) {
    return `${d.name}, ${d.code}: ${d.category.toLowerCase()}; ${plural(d.sections, "section")}; borrowed from ${plural(d.sources.length, "code")}, borrowed by ${plural(d.borrowers.length, "code")}`;
  }

  // share formats a borrowing's share of the borrowing code's sections.
  const share = (s) => (s > 0 && s < 0.005 ? "<1%" : `${Math.round(100 * s)}%`);

  // TIP_LEAST is the fewest sections a borrowing needs to be listed in the
  // tooltip: the single and handful-of-section matches are noise there.
  const TIP_LEAST = 10;

  // tipTable lays out one side of a code's account: the codes it borrowed
  // from, or the codes that borrowed from it, with the sections and the share
  // those are of the borrowing code's sections. A row the figure does not
  // draw, being too small or touching a code the figure leaves out, is grey.
  function tipTable(caption, all) {
    const rows = all.filter((r) => r.sections >= TIP_LEAST);
    const body = rows.length
      ? rows.map((r) => `<tr${r.in_figure ? "" : ' class="viz-tip-faint"'}><td>${esc(r.code)}</td><td class="num">${fmt(r.sections)}</td><td class="num">${share(r.share)}</td></tr>`).join("")
      : `<tr><td class="viz-tip-none" colspan="3">none</td></tr>`;
    return `<table><caption>${caption}</caption><thead><tr><th>Code</th><th class="num">Sections</th><th class="num">Share</th></tr></thead><tbody>${body}</tbody></table>`;
  }

  // tooltip is the text shown beside a hovered or focused code:
  // its standing, then every code it borrowed from and every code that
  // borrowed from it.
  function tooltip(d) {
    const corpus = d.corpus_code !== d.code ? `, ${esc(d.corpus_code)} in the corpus` : "";
    const steps = d.distance > 1 ? `, ${d.distance} steps from a Field code` : "";
    const hint = summary && summary.selected === d ? "Click the code to release it" : "Click the code to trace its line of descent";
    return [
      `<div class="viz-tip-title">${esc(d.name)} <span class="viz-tip-muted">${esc(d.code)}${corpus}</span></div>`,
      `<div>${esc(d.category)}${steps} · ${esc(d.region.name)} · ${fmt(d.sections)} sections, ${fmt(d.sections_matched)} matched to an earlier code</div>`,
      `<div class="viz-tip-tables">${tipTable("Borrowed from", d.allSources)}${tipTable("Borrowed by", d.allBorrowers)}</div>`,
      `<div class="viz-tip-muted">Borrowings of ${TIP_LEAST} sections or more. Share: of the borrowing code's sections. Grey: not drawn in the figure. ${hint}.</div>`,
    ].join("");
  }

  function update(s) {
    summary = s;
    titleEl.text(s.title);
    descEl.text(s.caption.replace(/<[^>]+>/g, ""));
    restyle();
    if (hovered) showTip(hovered);
    else tip.hidden = true;
  }

  function resize(w, h) {
    W = w;
    H = h;
    svg.attr("width", w).attr("height", h).attr("viewBox", [0, 0, w, h]);
    background.attr("width", w).attr("height", h);
    fit();
  }

  place();
  restyle();
  resize(width, height);
  return { node: wrapper, update, resize, fit, zoomBy, reveal, heightAt };
}

// table lays the codes out as an HTML table, the accessible form of the
// chart: each code with its category, sections, sources and borrowers.
export function table(summary) {
  const t = document.createElement("table");
  t.className = "viz-table";
  t.innerHTML = `<caption class="visually-hidden">${esc(summary.title)}</caption>
    <thead><tr><th scope="col">Code</th><th scope="col">Jurisdiction</th><th scope="col">Region</th><th scope="col" class="num">Year</th><th scope="col">Category</th><th scope="col" class="num">Sections</th><th scope="col" class="num">Matched</th><th scope="col">Borrowed from (sections, share of its sections)</th><th scope="col">Borrowed by</th></tr></thead>`;
  const body = document.createElement("tbody");
  for (const d of summary.graph.nodes) {
    const from = d.sources.map((l) => `${esc(l.source.code)}: ${fmt(l.sections_borrowed)} (${pct(l.sections_borrowed, d.sections)})`).join("; ") || "—";
    const by = d.borrowers.map((l) => esc(l.target.code)).join(", ") || "—";
    const tr = document.createElement("tr");
    tr.innerHTML = `<td>${esc(d.code)}</td><td>${esc(d.jurisdiction)}</td><td>${esc(d.region.name)}</td><td class="num">${d.year}</td><td>${esc(d.category)}</td><td class="num">${fmt(d.sections)}</td><td class="num">${fmt(d.sections_matched)}</td><td>${from}</td><td>${by}</td>`;
    body.appendChild(tr);
  }
  t.appendChild(body);
  return t;
}
