"use strict";
// Shared by all the pages.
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
// ops can replace OPS for a memory that needs extra cycles.
function stepper(says, draw, ops = OPS) {
  let n = 0;
  const show = () => {
    const d = draw(n, ops[n].w || [], ops[n].r || []);
    $("mem").innerHTML = d.table;
    $("outs").innerHTML = d.outs.map((o) => `<p>${o}</p>`).join("");
    $("cycle").textContent = n ? `Cycle ${n} of ${ops.length - 1}` : "Start";
    $("say").textContent = says[n];
    $("back").disabled = n === 0;
    $("next").textContent = n === ops.length - 1 ? "Start over" : "Next cycle";
  };
  $("back").onclick = () => { n--; show(); };
  $("next").onclick = () => { n = (n + 1) % ops.length; show(); };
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

// Put the ports into groups of up to M that take turns. Only the banks are pumped; each sees a group as one port.
// Returns the grouping with the fewest banks, then the one that does all reads before any write, then the fewest full groups.
function pumpPlan(F, W, R, M) {
  let best = null;
  for (let w = 0; w <= Math.ceil(W / M); w++) {
    for (let r = 0; r <= Math.ceil(R / M); r++) {
      const wo = Math.min(W, w * M), ro = Math.min(R, r * M);
      const f = Math.ceil((F + W - wo + R - ro) / M);
      if (!(f + w) || !(f + r)) continue;
      const names = (kind, from, to) => Array.from({ length: to - from }, (_, i) => `${kind} ${from + i}`);
      const mixed = [...names("Read", ro, R), ...names("Full", 0, F), ...names("Write", wo, W)];
      const rows = [
        ...fill("Full", f, mixed), ...fill("Write-only", w, names("Write", 0, wo)), ...fill("Read-only", r, names("Read", 0, ro)),
      ];
      const stepsWithout = (kind) => rows.flatMap((x) => x.slots.flatMap((s, i) => (s && !s.startsWith(kind) ? [i] : [])));
      // The last turn with a read must not come after the first turn with a write.
      const ordered = Math.max(-1, ...stepsWithout("Write")) <= Math.min(M, ...stepsWithout("Read"));
      const p = { rows, banks: lvtBanks(f, w, r), table: f + w > 1, ordered, f, w, r };
      const key = (x) => [x.banks, x.ordered ? 0 : 1, x.f];
      const diff = best ? key(p).map((v, i) => v - key(best)[i]).find((d) => d) : -1;
      if (diff < 0) best = p;
    }
  }
  return best;

  // Hand out turns one at a time, so that earlier names in the list go first.
  function fill(type, count, list) {
    return Array.from({ length: count }, (_, i) => ({
      type, slots: Array.from({ length: M }, (_, m) => list[m * count + i] || ""),
    }));
  }
}

// Chance that no bank is asked for more than k of n accesses, for independent, evenly spread random addresses.
function chanceMaxLoad(n, banks, k) {
  // Add one bank at a time. p[j] is the chance that the first b banks get j accesses with no bank above k,
  // among the ways to spread j accesses over those b banks.
  let p = [1, ...Array(n).fill(0)];
  for (let b = 1; b <= banks; b++) {
    p = p.map((_, j) => {
      let sum = 0, pick = Math.pow((b - 1) / b, j); // binomial chance that i of j land in this bank
      if (b === 1) return j <= k ? 1 : 0;
      for (let i = 0; i <= Math.min(j, k); i++) {
        sum += pick * p[j - i];
        pick *= (j - i) / (i + 1) / (b - 1);
      }
      return sum;
    });
  }
  return p[n];
}
const percent = (x) => (x <= 0 ? "0%" : x < 0.01 ? "<1%" : x > 0.99 && x < 1 ? ">99%" : Math.round(x * 100) + "%");
