"use strict";
// Two banks: even addresses in bank 0, odd in bank 1. Each bank does one read and one write per clock.
// When a bank is asked for more, the whole memory repeats the cycle until everyone has been served.
const BANKS = 2, bankOf = (a) => a % BANKS;

const CLOCKS = OPS.flatMap((op) => {
  const clocks = [];
  let w = op.w || [], r = op.r || [];
  do {
    const first = (x, i, all) => all.findIndex((y) => bankOf(y[1]) === bankOf(x[1])) === i;
    const wait = { w: w.filter((...x) => !first(...x)), r: r.filter((...x) => !first(...x)) };
    clocks.push({ w: w.filter(first), r: r.filter(first), wait });
    ({ w, r } = wait);
  } while (w.length + r.length);
  return clocks;
});

function stateBefore(n) {
  const s = { value: [0, 0, 0, 0], by: [null, null, null, null] };
  for (const c of CLOCKS.slice(0, n)) for (const [p, a, v] of c.w) { s.value[a] = v; s.by[a] = p; }
  return s;
}

stepper([
  "Every location starts at 0. Even addresses live in bank 0 and odd ones in bank 1. Each bank can do one read and one write per cycle.",
  "Writer 0 writes address 1 and writer 1 writes address 2. Those are in different banks, so both writes go through.",
  "The readers want addresses 1 and 2. Different banks again, so both are served.",
  "Writer 1 overwrites address 1. There is only one copy of each address, so A is gone.",
  "Conflict! Both readers want address 1, and bank 1 can do only one read. Reader 0 goes first, and reader 1 has to wait.",
  "The other ports wait while bank 1 serves reader 1. The same work took one cycle in the other designs, and takes two here.",
  "Writer 0 writes address 1 while reader 0 reads it. A bank can do one of each, so there is no conflict. The reader gets the old value, C.",
  "One cycle later, reader 0 reads address 1 again and gets D.",
], (n, writes, reads) => {
  const s = stateBefore(n), wait = CLOCKS[n].wait;
  let h = '<thead><tr><th colspan="2" scope="colgroup">Bank 0 (even)</th><th colspan="2" scope="colgroup">Bank 1 (odd)</th></tr>' +
    "<tr><th>Address</th><th>Value</th><th>Address</th><th>Value</th></tr></thead><tbody>";
  for (let row = 0; row < 2; row++) {
    h += "<tr>";
    for (let b = 0; b < BANKS; b++) {
      const a = row * BANKS + b, w = writes.find((x) => x[1] === a), pick = reads.some((x) => x[1] === a);
      h += `<th scope="row">${a}</th><td class="${s.by[a] === null ? "stale" : "a" + s.by[a]}${w ? " write" : ""}${pick ? " pick" : ""}">` +
        `${hex(s.value[a])}${w ? ` → ${hex(w[2])}` : ""}</td>`;
    }
    h += "</tr>";
  }
  return {
    table: h + "</tbody>",
    outs: [
      ...writes.map(([p, a, v]) => `Writer ${p}: address ${a} → bank ${bankOf(a)} → writes <strong>${hex(v)}</strong>`),
      ...reads.map(([r, a]) => `Reader ${r}: address ${a} → bank ${bankOf(a)} → <strong>${hex(s.value[a])}</strong>`),
      ...wait.r.map(([r, a]) => `Reader ${r}: address ${a} → bank ${bankOf(a)} is busy → <strong>waits</strong>`),
    ],
  };
}, CLOCKS);

// Conflict calculator.
// Average cycles needed when everyone waits for the busiest bank.
function averageCycles(n, banks, k) {
  let sum = 0;
  for (let t = 0; t * k < n; t++) sum += t === 0 ? 1 : 1 - chanceMaxLoad(n, banks, t * k);
  return sum;
}

function drawOdds() {
  const n = +$("n").value, k = +document.querySelector("[name=k]:checked").value;
  $("no").textContent = n;
  let h = '<thead><tr><th scope="col">Banks</th><th scope="col">Chance of a conflict</th><th scope="col">Average cycles needed</th></tr></thead><tbody>';
  for (let b = 1; b <= 128; b *= 2) {
    const c = Math.max(0, 1 - chanceMaxLoad(n, b, k));
    h += `<tr><th scope="row">${b}</th><td><span class="bar"><i style="width:${c * 100}%"></i></span> ${percent(c)}</td><td>${averageCycles(n, b, k).toFixed(2)}</td></tr>`;
  }
  $("odds").innerHTML = h + "</tbody>";
}
$("n").oninput = drawOdds;
document.querySelectorAll("[name=k]").forEach((x) => { x.onchange = drawOdds; });
drawOdds();
