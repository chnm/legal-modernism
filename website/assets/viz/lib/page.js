// The page's side of a visualization on the website: what every entry module
// (assets/viz/<name>/index.js) needs to find its place in the markup that
// layouts/partials/viz/figure.html writes, fetch its data, keep its view in
// the query string, and size its chart. The chart modules themselves read
// nothing from the page; this is the glue between them and Hugo.

import { ensureStyles } from "./style.js";

// mount finds a visualization's root element (the one with the given
// `data-viz` name, or the first on the page) and returns its parts: `root`;
// `src`, the URL of its data, a static file Hugo fingerprinted; `size`,
// "fullscreen" or "viewport"; and the elements the partial marked with
// `data-viz-part` (title, controls, legend, chart, caption, table), by name.
// It also loads the shared stylesheet and typefaces.
export function mount(name) {
  ensureStyles();
  const root = document.querySelector(name ? `[data-viz="${name}"]` : "[data-viz]");
  if (!root) throw new Error(`no visualization${name ? ` named ${name}` : ""} on the page`);
  const parts = {};
  for (const el of root.querySelectorAll("[data-viz-part]")) parts[el.dataset.vizPart] = el;
  return { root, src: root.dataset.src, size: root.dataset.vizSize || "viewport", ...parts };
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

// sizeChart gives a chart its height and keeps it as the window changes.
// A full-screen chart takes the window from its top edge down, less
// `reserve()`, the room to keep in view below it (for a caption), and no more
// than `aspect()` (width over height) says its drawing fills at that width;
// a viewport chart takes the height its width and aspect give it. Neither is
// shorter than `min`. `onResize(width, height)` is called, debounced, when
// the chart's box changes. It returns a function that sizes the chart again,
// for when something above it changes height.
export function sizeChart(viz, { aspect = () => 16 / 9, min = 480, reserve = () => 0, pad = 24, onResize = () => {} } = {}) {
  const chart = viz.chart;
  function size() {
    const wanted = chart.clientWidth / aspect() + pad;
    let height = wanted;
    if (viz.size === "fullscreen") {
      const top = chart.getBoundingClientRect().top + window.scrollY;
      height = Math.min(window.innerHeight - top - reserve(), wanted);
    }
    chart.style.height = `${Math.round(Math.max(min, height))}px`;
  }
  window.addEventListener("resize", size);
  let timer = null;
  new ResizeObserver(() => {
    clearTimeout(timer);
    timer = setTimeout(() => onResize(chart.clientWidth, chart.clientHeight), 80);
  }).observe(chart);
  size();
  return size;
}
