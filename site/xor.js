"use strict";
// bank[p] is what writer p's banks hold. All banks with the same writer hold the same data.
function stateBefore(n) {
  const bank = [[0, 0, 0, 0], [0, 0, 0, 0]];
  for (const c of OPS.slice(0, n)) {
    const stored = (c.w || []).map(([p, a, v]) => [p, a, v ^ bank[1 - p][a]]);
    for (const [p, a, v] of stored) bank[p][a] = v;
  }
  return bank;
}

stepper([
  "Every bank starts at 0, so every location reads as 0 ⊕ 0 = 0. Nothing is happening yet.",
  "Both writers write at once. Each looks up what the other writer’s bank holds at its address. Both find 0, so A and B are stored unchanged.",
  "Both readers read. Each XORs its two banks together to get the value.",
  "Writer 1 writes C to address 1, where writer 0’s banks hold A. It stores C ⊕ A, which is 6.",
  "Both readers read address 1. A ⊕ 6 cancels the A and leaves C.",
  "Writer 0 writes D to address 1, so it stores D ⊕ 6, which is B. Reader 0 reads the address in the same cycle and still gets the old value, C.",
  "One cycle later, reader 0 reads address 1 again: B ⊕ 6 is D.",
], (n, writes, reads) => {
  const bank = stateBefore(n);
  // Each column is one bank: [kind of port that reads it, that port, writer that fills it].
  const cols = [["r", 0, 0], ["r", 0, 1], ["r", 1, 0], ["r", 1, 1], ["w", 0, 1], ["w", 1, 0]];
  let h = '<thead><tr><th rowspan="2" scope="col">Addr.</th><th colspan="2" scope="colgroup">Reader 0’s banks</th>' +
    '<th colspan="2" scope="colgroup">Reader 1’s banks</th><th scope="col">W0 checks</th><th scope="col">W1 checks</th></tr><tr>' +
    cols.map((c) => `<th>from W${c[2]}</th>`).join("") + "</tr></thead><tbody>";
  for (let a = 0; a < 4; a++) {
    h += `<tr><th scope="row">${a}</th>`;
    for (const [kind, port, p] of cols) {
      const w = writes.find((x) => x[0] === p && x[1] === a);
      const pick = (kind === "r" ? reads : writes).some((x) => x[0] === port && x[1] === a);
      h += `<td class="a${p}${w ? " write" : ""}${pick ? " pick" : ""}">${hex(bank[p][a])}${w ? `→${hex(w[2] ^ bank[1 - p][a])}` : ""}</td>`;
    }
    h += "</tr>";
  }
  return {
    table: h + "</tbody>",
    outs: [
      ...writes.map(([p, a, v]) => `Writer ${p}: address ${a} → ${hex(v)} ⊕ ${hex(bank[1 - p][a])} → stores <strong>${hex(v ^ bank[1 - p][a])}</strong>`),
      ...reads.map(([r, a]) => `Reader ${r}: address ${a} → ${hex(bank[0][a])} ⊕ ${hex(bank[1][a])} → <strong>${hex(bank[0][a] ^ bank[1][a])}</strong>`),
    ],
  };
});

calculator((F, W, R) => {
  const writers = F + W, all = F + W + R;
  const name = (i) => (i < F ? "Full " + i : i < writers ? "Write " + (i - F) : "Read " + (i - writers));
  let h = "<thead><tr><th>Looks up ↓ Writes →</th>", n = 0;
  for (let w = 0; w < writers; w++) h += `<th scope="col">${name(w)}</th>`;
  h += "</tr></thead><tbody>";
  for (let r = 0; r < all; r++) {
    h += `<tr><th scope="row">${name(r)}</th>`;
    for (let w = 0; w < writers; w++) {
      if (r === w && r >= F) h += '<td class="own" title="A write-only port never needs its own data back">–</td>';
      else h += `<td class="${r >= F && r < writers ? "sdp" : "tdp"}" data-b="${++n}">${n}</td>`;
    }
    h += "</tr>";
  }
  const extra = W * (writers - 1);
  return {
    table: h + "</tbody>",
    total: `<strong>${plural(n, "bank")}</strong>${extra ? `, including ${extra} just for write-only ports to look up the other writers’ data` : ""}. An LVT memory with these ports needs ${lvtBanks(F, W, R)}, plus its table` +
      (W + R ? `, and an XOR memory with ${all} full ports needs ${xorBanks(all, 0, 0)}.` : "."),
  };
});
