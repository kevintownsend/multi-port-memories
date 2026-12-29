"use strict";
// What each method costs for the chosen ports. One copy is enough block RAM to hold all the data once.
const CLOCK = 2, SPLIT = 16; // Memory clock multiple for multi-pumping, and number of banks for banking.

calculator((F, W, R) => {
  const ports = F + W + R, writers = F + W;
  const pumped = pumpPlan(F, W, R, CLOCK), lvt = lvtBanks(F, W, R), xor = xorBanks(F, W, R);
  const conflicts = percent(1 - chanceMaxLoad(ports, SPLIT, 2));
  const row = (page, name, copies, cost) =>
    `<li><div><a href="${page}.html">${name}</a><strong>${copies} ${copies === 1 ? "copy" : "copies"}</strong></div>` +
    `<div><div class="copies" aria-hidden="true">${`<i${page === "banking" ? ' class="cut"' : ""}></i>`.repeat(copies)}</div><p>${cost}</p></div></li>`;
  return {
    table:
      row("banking", "Banking", 1, ports < 3 ? "Two ports never have to wait."
        : `Split into ${SPLIT} banks, ports collide in ${conflicts} of cycles, and some have to wait.`) +
      row("multipumping", "Multi-pumping", pumped.banks, `At ${CLOCK}×, your logic can run at no more than half the block RAMs’ top speed.` +
        (pumped.banks > 1 && pumped.table ? " It also needs a live value table." : "")) +
      row("lvt", "Live value table", lvt, lvt === 1 ? "One block RAM already serves these ports, so there is no table."
        : writers === 1 ? "With one writer there is nothing to choose between. These are plain copies, one per read-only port."
          : `Plus logic for a table that stores ${plural(Math.ceil(Math.log2(writers)), "bit")} per address.`) +
      row("xor", "XOR", xor, writers === 1 ? "With one writer there is nothing to cancel, so these are plain copies too."
        : "No table, just XOR gates and some forwarding logic."),
    total: ports < 3 ? "<strong>One block RAM is enough.</strong> It already has two ports, so you do not need any of these."
      : W + R ? `If all ${ports} ports had to read and write, a live value table would need ${lvtBanks(ports, 0, 0)} copies and XOR would need ${xorBanks(ports, 0, 0)}.`
        : "Does every port really need to read and write? Making some of them read-only or write-only saves block RAM.",
  };
});
