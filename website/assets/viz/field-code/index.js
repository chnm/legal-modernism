// The Field Code network's page (/visualizations/field-code/): it fetches the
// data, draws the chart of chart.js on the stage that
// layouts/visualizations/page.html writes, in place of the still picture, and
// wires the controls of _partials/viz/controls/field-code.html.

import { mount, getJSON, message, queryState, sizeChart } from "../lib/page.js";
import { graph, summarize, network, table, legend } from "./chart.js";

const viz = mount("field-code");
const controls = viz.controls;
const el = {
  state: controls.querySelector("[name=state]"),
  color: controls.elements.color,
  zoomIn: controls.querySelector("[data-action=zoom-in]"),
  zoomOut: controls.querySelector("[data-action=zoom-out]"),
  reset: controls.querySelector("[data-action=reset]"),
};

// The view: the code traced (a click on it), or the state all of whose codes
// are traced (the menu), and the coloring; in the query string as `code`,
// `state` and `color=region`.
const url = queryState({ code: null, state: null, color: "distance" });
let state = url.read();
let g = null;
let net = null;

function render() {
  const s = summarize(g, state);
  if (!s.selected) state.code = null; // not a code in the data
  if (!s.state) state.state = null;
  state.color = s.color;
  viz.caption.innerHTML = s.caption;
  net.update(s);
  // The page's legend is the row itself, so it takes the swatches alone.
  viz.legend.replaceChildren(...legend(s).childNodes);
  viz.table.replaceChildren(table(s));
  el.state.value = state.state || "";
  el.color.value = state.color;
  url.write(state);
}

controls.addEventListener("submit", (event) => event.preventDefault());
el.state.addEventListener("change", () => {
  state.state = el.state.value || null;
  state.code = null;
  render();
  if (state.state) net.fit();
});
for (const input of el.color) {
  input.addEventListener("change", () => { state.color = el.color.value; render(); });
}
el.reset.addEventListener("click", () => net.fit());
el.zoomIn.addEventListener("click", () => net.zoomBy(1.4));
el.zoomOut.addEventListener("click", () => net.zoomBy(1 / 1.4));

(async () => {
  let data;
  try {
    data = await getJSON(viz.src);
  } catch (err) {
    viz.caption.textContent = "The network could not be loaded.";
    message(viz.chart, err.message);
    return;
  }
  g = graph(data.codes, data.borrowings);

  el.state.replaceChildren(
    Object.assign(document.createElement("option"), { value: "", textContent: "None" }),
    ...g.states.map((s) => Object.assign(document.createElement("option"), { value: s.state, textContent: s.name })),
  );
  el.state.disabled = false;

  // The network replaces the still picture once it is drawn.
  net = network(g, {
    width: viz.chart.clientWidth || 1200,
    height: viz.chart.clientHeight || 700,
    onSelect: (code) => { state.code = code; state.state = null; render(); },
  });
  viz.chart.replaceChildren(net.node);
  sizeChart(viz, { natural: net.heightAt, onResize: (w, h) => net.resize(w, h) });
  render();
  if (state.code) net.reveal(state.code);
})();
