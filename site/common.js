"use strict";
// Shared by the method pages.
const $ = (id) => document.getElementById(id);
const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

// The example every method page runs. Values are hex digits, so XOR works on them too.
// w: [writer, address, value], r: [reader, address]
const OPS = [
  {},
  { w: [[0, 1, 0xa], [1, 2, 0xb]] },
  { r: [[0, 1], [1, 2]] },
  { w: [[1, 1, 0xc]] },
  { r: [[0, 1], [1, 1]] },
  { w: [[0, 1, 0xd]], r: [[0, 1]] },
  { r: [[0, 1], [1, 2]] },
];
const hex = (v) => v.toString(16).toUpperCase();

// says: one caption per cycle. draw(n, writes, reads) returns {table, outs} as HTML.
function stepper(says, draw) {
  let n = 0;
  const show = () => {
    const d = draw(n, OPS[n].w || [], OPS[n].r || []);
    $("mem").innerHTML = d.table;
    $("outs").innerHTML = d.outs.map((o) => `<p>${o}</p>`).join("");
    $("cycle").textContent = n ? `Cycle ${n} of ${OPS.length - 1}` : "Start";
    $("say").textContent = says[n];
    $("back").disabled = n === 0;
    $("next").textContent = n === OPS.length - 1 ? "Start over" : "Next cycle";
  };
  $("back").onclick = () => { n--; show(); };
  $("next").onclick = () => { n = (n + 1) % OPS.length; show(); };
  show();
}

// Bank counts. A lone full port still needs one bank.
const lvtBanks = (F, W, R) => Math.max(1, F * (F - 1) / 2 + F * W + R * (F + W));
const xorBanks = (F, W, R) => (F + W) * (F + W + R) - W;

// draw(F, W, R) returns {table, total} as HTML.
function calculator(draw) {
  const show = () => {
    const [F, W, R] = ["F", "W", "R"].map((k) => { $(k + "o").textContent = $(k).value; return +$(k).value; });
    const d = !(F + W) || !(F + R)
      ? { table: "", total: `Add a port that can ${F + W ? "read" : "write"}.` }
      : draw(F, W, R);
    $("grid").innerHTML = d.table;
    $("total").innerHTML = d.total;
  };
  ["F", "W", "R"].forEach((k) => { $(k).oninput = show; });
  document.querySelectorAll("[data-p]").forEach((b) => {
    b.onclick = () => { b.dataset.p.split(",").forEach((v, i) => { $("FWR"[i]).value = v; }); show(); };
  });
  const mark = (bank) => $("grid").querySelectorAll("td").forEach((td) => td.classList.toggle("hot", !!bank && td.dataset.b === bank));
  $("grid").onmouseover = (e) => mark(e.target.dataset.b);
  $("grid").onmouseleave = () => mark();
  show();
}
