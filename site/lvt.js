"use strict";
const $ = (id) => document.getElementById(id);

// Step-through example. The memory is simulated, so the picture always follows from these operations.
// w: [writer, address, value], r: [reader, address]
const CYCLES = [
  { say: "Every location starts at 0. The table starts out pointing at writer 0. Nothing is happening yet." },
  { w: [[0, 1, "A"], [1, 2, "B"]], say: "Both writers write at once. Each updates its own copy for every reader, and puts its number in the table." },
  { r: [[0, 1], [1, 2]], say: "Both readers read. Each looks up its address in the table, then takes the value from that writer’s copy." },
  { w: [[1, 1, "C"]], say: "Writer 1 overwrites address 1, which writer 0 wrote earlier. Writer 0’s copies still hold A." },
  { r: [[0, 1], [1, 1]], say: "Both readers read address 1. The table says W1, so they get C and ignore the outdated A." },
  { w: [[0, 1, "D"]], r: [[0, 1]], say: "Writer 0 writes address 1 while reader 0 reads it. The write has not landed yet, so the reader gets the old value, C." },
  { r: [[0, 1], [1, 2]], say: "One cycle later, reader 0 reads address 1 again and gets D." },
];

function stateBefore(n) {
  const s = { lvt: [0, 0, 0, 0], bank: [["0", "0", "0", "0"], ["0", "0", "0", "0"]] };
  for (const c of CYCLES.slice(0, n)) {
    for (const [p, a, v] of c.w || []) { s.lvt[a] = p; s.bank[p][a] = v; }
  }
  return s;
}

let cycle = 0;
function drawStep() {
  const c = CYCLES[cycle], s = stateBefore(cycle), writes = c.w || [], reads = c.r || [];
  let h = '<thead><tr><th rowspan="2" scope="col">Address</th><th rowspan="2" scope="col">Table</th>' +
    '<th colspan="2" scope="colgroup">Reader 0’s banks</th><th colspan="2" scope="colgroup">Reader 1’s banks</th></tr>' +
    "<tr><th>from W0</th><th>from W1</th><th>from W0</th><th>from W1</th></tr></thead><tbody>";
  for (let a = 0; a < 4; a++) {
    const live = s.lvt[a], tw = writes.find((w) => w[1] === a), read = reads.some((r) => r[1] === a);
    h += `<tr><th scope="row">${a}</th><td class="a${live}${tw ? " write" : ""}${read ? " pick" : ""}">W${live}${tw && tw[0] !== live ? `→W${tw[0]}` : ""}</td>`;
    for (let r = 0; r < 2; r++) {
      for (let p = 0; p < 2; p++) {
        const w = tw && tw[0] === p, pick = live === p && reads.some((x) => x[0] === r && x[1] === a);
        h += `<td class="${live === p ? "a" + p : "stale"}${w ? " write a" + p : ""}${pick ? " pick" : ""}">${s.bank[p][a]}${w ? ` → ${tw[2]}` : ""}</td>`;
      }
    }
    h += "</tr>";
  }
  $("mem").innerHTML = h + "</tbody>";
  $("cycle").textContent = cycle ? `Cycle ${cycle} of ${CYCLES.length - 1}` : "Start";
  $("say").textContent = c.say;
  $("outs").innerHTML = reads.map(([r, a]) =>
    `<p>Reader ${r}: address ${a} → table says W${s.lvt[a]} → <strong>${s.bank[s.lvt[a]][a]}</strong></p>`).join("");
  $("back").disabled = cycle === 0;
  $("next").textContent = cycle === CYCLES.length - 1 ? "Start over" : "Next cycle";
}
$("back").onclick = () => { cycle--; drawStep(); };
$("next").onclick = () => { cycle = (cycle + 1) % CYCLES.length; drawStep(); };

// Bank calculator
const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
function drawGrid() {
  const [F, W, R] = ["F", "W", "R"].map((k) => { $(k + "o").textContent = $(k).value; return +$(k).value; });
  const writers = F + W, readers = F + R;
  if (!writers || !readers) {
    $("grid").innerHTML = "";
    $("total").textContent = `Add a port that can ${writers ? "read" : "write"}.`;
    return;
  }
  const name = (i, other) => (i < F ? "Full " + i : other + (i - F));
  let h = '<thead><tr><th><span>Reads ↓ Writes →</span></th>';
  for (let w = 0; w < writers; w++) h += `<th scope="col">${name(w, "Write ")}</th>`;
  h += "</tr></thead><tbody>";
  let n = 0;
  const id = {}, lone = F === 1 && W === 0;
  for (let r = 0; r < readers; r++) {
    h += `<tr><th scope="row">${name(r, "Read ")}</th>`;
    for (let w = 0; w < writers; w++) {
      if (r === w && r < F) {
        if (lone && R === 0) h += `<td class="sdp" data-b="${++n}">${n}</td>`;
        else h += '<td class="own" title="Reads its own writes from a bank it already shares">–</td>';
        continue;
      }
      const shared = r < F && w < F, k = shared ? Math.min(r, w) + "," + Math.max(r, w) : r + ":" + w;
      if (!id[k]) id[k] = ++n;
      const tdp = r < F || (lone && id[k] === 1);
      h += `<td class="${tdp ? "tdp" : "sdp"}" data-b="${id[k]}">${id[k]}</td>`;
    }
    h += "</tr>";
  }
  $("grid").innerHTML = h + "</tbody>";
  const all = F + W + R, allFull = Math.max(1, all * (all - 1) / 2), xor = writers * (writers + R) - W;
  const bits = Math.ceil(Math.log2(writers));
  $("total").innerHTML = `<strong>${plural(n, "bank")}</strong>. An XOR memory with these ports needs ${xor}` +
    (W + R ? `, and an LVT memory with ${all} full ports needs ${allFull}. ` : ". ") +
    (bits ? `The table stores ${plural(bits, "bit")} per address.` : "With one writer there is nothing to choose between, so you need no table.") +
    (F > 1 ? " Numbers that appear twice are one bank shared by two full ports." : "");
}
["F", "W", "R"].forEach((k) => { $(k).oninput = drawGrid; });
document.querySelectorAll("[data-p]").forEach((b) => {
  b.onclick = () => { b.dataset.p.split(",").forEach((v, i) => { $("FWR"[i]).value = v; }); drawGrid(); };
});
$("grid").onmouseover = (e) => {
  const b = e.target.dataset.b;
  $("grid").querySelectorAll("td").forEach((td) => td.classList.toggle("hot", !!b && td.dataset.b === b));
};
$("grid").onmouseleave = () => $("grid").querySelectorAll(".hot").forEach((td) => td.classList.remove("hot"));

drawStep();
drawGrid();
