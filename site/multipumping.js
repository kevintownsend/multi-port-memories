"use strict";
// One true dual-port block RAM at twice the system clock: both reads in the first half, both writes in the second.
function stateBefore(n) {
  const s = { value: [0, 0, 0, 0], by: [null, null, null, null] };
  for (const c of OPS.slice(0, n)) for (const [p, a, v] of c.w || []) { s.value[a] = v; s.by[a] = p; }
  return s;
}

stepper([
  "One block RAM, and every location starts at 0. Its two ports serve the readers in the first half of each cycle and the writers in the second.",
  "Both writers write. Nobody is reading, so the first half is idle. In the second half, each writer has a block RAM port to itself.",
  "Both readers read, in the first half. The second half is idle.",
  "Writer 1 overwrites address 1. There is only one copy of the memory, so A is really gone.",
  "Both readers read address 1 in the first half and get C.",
  "Writer 0 writes address 1 while reader 0 reads it. The read goes first, so the reader gets the old value, C.",
  "One cycle later, reader 0 reads address 1 again and gets D.",
], (n, writes, reads) => {
  const s = stateBefore(n);
  const color = (a) => (s.by[a] === null ? "stale" : "a" + s.by[a]);
  let h = '<thead><tr><th scope="col">Address</th><th scope="col">First half: reads</th><th scope="col">Second half: writes</th></tr></thead><tbody>';
  for (let a = 0; a < 4; a++) {
    const w = writes.find((x) => x[1] === a), v = hex(s.value[a]);
    h += `<tr><th scope="row">${a}</th><td class="${color(a)}${reads.some((r) => r[1] === a) ? " pick" : ""}">${v}</td>` +
      `<td class="${w ? "stale write a" + w[0] : color(a)}">${v}${w ? ` → ${hex(w[2])}` : ""}</td></tr>`;
  }
  const port = (p) => "AB"[p];
  return {
    table: h + "</tbody>",
    outs: [
      ...reads.map(([r, a]) => `First half, port ${port(r)}: reader ${r} reads address ${a} → <strong>${hex(s.value[a])}</strong>`),
      ...writes.map(([p, a, v]) => `Second half, port ${port(p)}: writer ${p} writes <strong>${hex(v)}</strong> to address ${a}`),
    ],
  };
});

calculator((F, W, R) => {
  const M = +$("M").value, p = pumpPlan(F, W, R, M), plain = lvtBanks(F, W, R);
  let h = "<thead><tr><th>Group</th>";
  for (let m = 1; m <= M; m++) h += `<th scope="col">Turn ${m}</th>`;
  h += "</tr></thead><tbody>";
  p.rows.forEach((row, i) => {
    h += `<tr><th scope="row">${"ABCDEFGHIJKLMNOP"[i]} (${row.type.toLowerCase()})</th>`;
    for (const s of row.slots) h += s ? `<td class="slot ${s.startsWith("Read") ? "sdp" : "tdp"}">${s}</td>` : '<td class="slot own">idle</td>';
    h += "</tr>";
  });
  const { f, w, r } = p, count = (n, kind) => (n ? [`${n} ${kind}`] : []);
  const groups = [...count(f, "full"), ...count(w, "write-only"), ...count(r, "read-only")].join(", ");
  const sum = `${f}·${Math.max(0, f - 1)}/2 + ${f}·${w} + ${r}·(${f} + ${w}) = ${p.banks}`;
  const how = f + w + r === 1 ? "Everything fits in one group, so one port of a block RAM is enough. "
    : `<br>Groups: ${groups}.<br>Banks: ${sum}.<br>`;
  const speed = ["", "", "half", "a third", "a quarter"][M];
  return {
    table: h + "</tbody>",
    total: `<strong>${plural(p.banks, "bank")}</strong>${p.banks > 1 && p.table ? " plus a live value table" : ""}. ` + how +
      (M === 1 ? "This is an ordinary memory with no pumping."
        : `Without pumping, an LVT memory needs ${plain}. Your logic can run at no more than ${speed} of the block RAMs’ top clock speed. ` +
          (p.ordered ? "No read comes after a write, so reads can still return the old value."
            : "Some reads take their turn after writes, so a read can see a value written in the same cycle, unless the design prevents it.")),
  };
});
$("M").oninput = () => { $("Mo").textContent = $("M").value + "×"; $("F").oninput(); };
$("M").oninput();
