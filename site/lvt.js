"use strict";
// The memory is simulated from OPS, so the picture always follows from the operations.
function stateBefore(n) {
  const s = { lvt: [0, 0, 0, 0], bank: [[0, 0, 0, 0], [0, 0, 0, 0]] };
  for (const c of OPS.slice(0, n)) for (const [p, a, v] of c.w || []) { s.lvt[a] = p; s.bank[p][a] = v; }
  return s;
}

stepper([
  "Every location starts at 0. The table starts out pointing at writer 0. Nothing is happening yet.",
  "Both writers write at once. Each updates its own copy for every reader, and puts its number in the table.",
  "Both readers read. Each looks up its address in the table, then takes the value from that writer’s copy.",
  "Writer 1 overwrites address 1, which writer 0 wrote earlier. Writer 0’s copies still hold A.",
  "Both readers read address 1. The table says W1, so they get C and ignore the outdated A.",
  "Writer 0 writes address 1 while reader 0 reads it. The write has not landed yet, so the reader gets the old value, C.",
  "One cycle later, reader 0 reads address 1 again and gets D.",
], (n, writes, reads) => {
  const s = stateBefore(n);
  let h = '<thead><tr><th rowspan="2" scope="col">Address</th><th rowspan="2" scope="col">Table</th>' +
    '<th colspan="2" scope="colgroup">Reader 0’s banks</th><th colspan="2" scope="colgroup">Reader 1’s banks</th></tr>' +
    "<tr><th>from W0</th><th>from W1</th><th>from W0</th><th>from W1</th></tr></thead><tbody>";
  for (let a = 0; a < 4; a++) {
    const live = s.lvt[a], tw = writes.find((w) => w[1] === a), read = reads.some((r) => r[1] === a);
    h += `<tr><th scope="row">${a}</th><td class="a${live}${tw ? " write" : ""}${read ? " pick" : ""}">W${live}${tw && tw[0] !== live ? `→W${tw[0]}` : ""}</td>`;
    for (let r = 0; r < 2; r++) {
      for (let p = 0; p < 2; p++) {
        const w = tw && tw[0] === p, pick = live === p && reads.some((x) => x[0] === r && x[1] === a);
        h += `<td class="${live === p ? "a" + p : "stale"}${w ? " write a" + p : ""}${pick ? " pick" : ""}">${hex(s.bank[p][a])}${w ? ` → ${hex(tw[2])}` : ""}</td>`;
      }
    }
    h += "</tr>";
  }
  return {
    table: h + "</tbody>",
    outs: reads.map(([r, a]) => `Reader ${r}: address ${a} → table says W${s.lvt[a]} → <strong>${hex(s.bank[s.lvt[a]][a])}</strong>`),
  };
});

calculator((F, W, R) => {
  const writers = F + W, name = (i, other) => (i < F ? "Full " + i : other + (i - F));
  let h = "<thead><tr><th>Reads ↓ Writes →</th>", n = 0;
  for (let w = 0; w < writers; w++) h += `<th scope="col">${name(w, "Write ")}</th>`;
  h += "</tr></thead><tbody>";
  const id = {}, lone = F === 1 && W === 0;
  for (let r = 0; r < F + R; r++) {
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
  const all = F + W + R, bits = Math.ceil(Math.log2(writers));
  return {
    table: h + "</tbody>",
    total: `<strong>${plural(n, "bank")}</strong>. An XOR memory with these ports needs ${xorBanks(F, W, R)}` +
      (W + R ? `, and an LVT memory with ${all} full ports needs ${lvtBanks(all, 0, 0)}. ` : ". ") +
      (n === 1 && bits ? "A single true dual-port bank already serves both ports, so you need no table." : bits ? `The table stores ${plural(bits, "bit")} per address.` : "With one writer there is nothing to choose between, so you need no table.") +
      (F > 1 ? " Numbers that appear twice are one bank shared by two full ports." : ""),
  };
});
