// The page's side of a visualization on the website: what every entry module
// (assets/viz/<name>/index.js) needs to find its place in the markup that
// layouts/visualizations/page.html writes, fetch its data, keep its view in
// the query string, and size its chart. The chart modules themselves read
// nothing from the page; this is the glue between them and Hugo.

import { ensureStyles } from "./style.js";

// mount finds a visualization's root element (the one with the given
// `data-viz` name, or the first on the page) and returns its parts: `root`;
// `src`, the URL of its data, a static file Hugo fingerprinted; and the
// elements the template marked with `data-viz-part` (controls, legend, chart,
// caption, table), by name. The page has its own stylesheet and typefaces, so
// only the chart's part of the shared stylesheet is loaded.
export function mount(name) {
  ensureStyles({ page: false, webfonts: false });
  const root = document.querySelector(name ? `[data-viz="${name}"]` : "[data-viz]");
  if (!root) throw new Error(`no visualization${name ? ` named ${name}` : ""} on the page`);
  const parts = {};
  for (const el of root.querySelectorAll("[data-viz-part]")) parts[el.dataset.vizPart] = el;
  return { root, src: root.dataset.src, ...parts };
}

// getJSON fetches a static JSON file.
export async function getJSON(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status} ${r.statusText}`.trim());
  return r.json();
}

// message replaces a chart with a line of text: loading, or what went wrong.
export function message(chart, text) {
  chart.replaceChildren(Object.assign(document.createElement("p"), { className: "viz-message", textContent: text }));
}

// queryState keeps a view in the query string, so that a view can be shared.
// `defaults` names the parameters and their default values; `read()` returns
// the state the URL asks for, and `write(state)` puts a state in the URL,
// leaving out whatever is null, empty or the default.
export function queryState(defaults) {
  return {
    read() {
      const q = new URLSearchParams(location.search);
      const state = {};
      for (const [key, value] of Object.entries(defaults)) state[key] = q.get(key) || value;
      return state;
    },
    write(state) {
      const q = new URLSearchParams(location.search);
      for (const [key, value] of Object.entries(defaults)) {
        if (state[key] == null || state[key] === "" || state[key] === value) q.delete(key);
        else q.set(key, state[key]);
      }
      const qs = q.toString();
      history.replaceState(null, "", qs ? `${location.pathname}?${qs}` : location.pathname);
    },
  };
}

// sizeChart keeps a chart in step with its box. The stage's height is the
// stylesheet's: the window, less the room the controls, legend and caption
// take, so that they are in view together (assets/css/main.css). `natural(width)`,
// if given, is the height the drawing fills at that width; the stage is made
// no taller than that, so a wide window does not leave it half empty, and
// never shorter than `min`. `onResize(width, height)` is called, debounced,
// when the chart's box changes, and once at the start.
export function sizeChart(viz, { natural = null, min = 480, onResize = () => {} } = {}) {
  const chart = viz.chart;
  function cap() {
    if (natural) chart.style.maxHeight = `${Math.round(Math.max(min, natural(chart.clientWidth)))}px`;
  }
  let timer = null;
  new ResizeObserver(() => {
    cap();
    clearTimeout(timer);
    timer = setTimeout(() => onResize(chart.clientWidth, chart.clientHeight), 80);
  }).observe(chart);
  cap();
  onResize(chart.clientWidth, chart.clientHeight);
}
