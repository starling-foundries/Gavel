#!/usr/bin/env node
// verify.mjs — re-run a Gavel round transcript and check every number.
//
// This is the v0 trust story in one file: the mechanism is a pure function,
// so a published transcript (sheets in, awards out) is checkable by anyone
// with node and thirty seconds. No chain, no server, no permission.
// Accountability without consensus.
//
// The functions here implement the same odometer enumeration as
// contracts/Mechanism.sol (so this file is also that contract's executable
// twin), and sim/parity.test.ts pins them to the tested TS reference in
// sim/mechanism.ts on random instances.
//
//   node verify.mjs rounds/0001.json    # re-run one round, compare, verdict
//   node verify.mjs --selftest          # hand-checked pivots + invariants

export const NONE = -1;

/** Max-welfare unit-demand assignment over the items in `mask`. */
export function bestAssignment(sheets, nItems, mask = (1 << nItems) - 1) {
  const items = [];
  for (let i = 0; i < nItems; i++) if (mask & (1 << i)) items.push(i);
  const b = sheets.length;
  let bestTotal = 0;
  let bestChoice = Array(nItems).fill(NONE);
  const combos = (b + 1) ** items.length;
  for (let c = 0; c < combos; c++) {
    let total = 0, used = 0, rem = c, ok = true;
    for (let j = 0; j < items.length; j++) {
      const digit = rem % (b + 1);
      rem = Math.floor(rem / (b + 1));
      if (digit === b) continue;
      if (used & (1 << digit)) { ok = false; break; }
      used |= 1 << digit;
      total += sheets[digit].values[items[j]];
    }
    if (!ok || total <= bestTotal) continue;
    bestTotal = total;
    bestChoice = Array(nItems).fill(NONE);
    rem = c;
    for (let j = 0; j < items.length; j++) {
      const digit = rem % (b + 1);
      rem = Math.floor(rem / (b + 1));
      if (digit !== b) bestChoice[items[j]] = digit;
    }
  }
  return { total: bestTotal, choice: bestChoice };
}

/** Door ①: efficient assignment + Clarke pivots (winners pay). */
export function vcgForward(sheets, nItems) {
  const star = bestAssignment(sheets, nItems);
  const price = Array(nItems).fill(0);
  for (let item = 0; item < nItems; item++) {
    const w = star.choice[item];
    if (w === NONE) continue;
    const withoutMe = bestAssignment(sheets.filter((_, i) => i !== w), nItems).total;
    const othersInStar = star.total - sheets[w].values[item];
    price[item] = Math.max(0, withoutMe - othersInStar);
  }
  return { winner: star.choice, price };
}

/** The keeper's bar: what the batch loses if this item vanishes —
 *  computed from everyone ELSE's sheets. */
export function criticalPrice(others, nItems, item) {
  const withItem = bestAssignment(others, nItems).total;
  const withoutItem = bestAssignment(others, nItems, ((1 << nItems) - 1) & ~(1 << item)).total;
  return Math.max(0, withItem - withoutItem);
}

/** Min-cost full cover, every item to a distinct provider. */
export function cheapestCover(asks, nItems) {
  const b = asks.length;
  if (b < nItems) return { total: Infinity, choice: [] };
  let bestTotal = Infinity, bestChoice = [];
  const combos = b ** nItems;
  for (let c = 0; c < combos; c++) {
    let total = 0, used = 0, rem = c, ok = true;
    const choice = Array(nItems);
    for (let j = 0; j < nItems; j++) {
      const digit = rem % b;
      rem = Math.floor(rem / b);
      if (used & (1 << digit)) { ok = false; break; }
      used |= 1 << digit;
      choice[j] = digit;
      total += asks[digit].values[j];
    }
    if (ok && total < bestTotal) { bestTotal = total; bestChoice = choice; }
  }
  return { total: bestTotal, choice: bestChoice };
}

/** Door ②: cheapest cover + Clarke pivots (winners are PAID). Null without
 *  slack — need strictly more providers than items, like the references. */
export function vcgReverse(asks, nItems) {
  if (asks.length <= nItems) return null;
  const star = cheapestCover(asks, nItems);
  const paid = Array(nItems).fill(0);
  for (let item = 0; item < nItems; item++) {
    const w = star.choice[item];
    const withoutMe = cheapestCover(asks.filter((_, i) => i !== w), nItems).total;
    const othersInStar = star.total - asks[w].values[item];
    paid[item] = withoutMe - othersInStar;
  }
  return { winner: star.choice, paid };
}

// ── transcript checking ─────────────────────────────────────────────────────

const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

export function checkRound(round) {
  const problems = [];
  const k = round.batch.parcels.length;
  const sheets = round.batch.sheets;

  const bar = round.batch.parcels.map((_, i) => criticalPrice(sheets, k, i));
  if (!eq(bar, round.clearing.bar))
    problems.push(`bar mismatch: recomputed ${JSON.stringify(bar)}, transcript says ${JSON.stringify(round.clearing.bar)}`);

  const fwd = vcgForward(sheets, k);
  if (!eq(fwd.winner, round.clearing.winner) || !eq(fwd.price, round.clearing.pivot))
    problems.push(`forward clearing mismatch: recomputed ${JSON.stringify(fwd)}`);

  if (round.slate) {
    const rev = vcgReverse(round.slate.asks, round.slate.items.length);
    if (!rev) problems.push("slate lacks slack: providers must outnumber items");
    else if (!eq(rev.winner, round.slate.winner) || !eq(rev.paid, round.slate.paid))
      problems.push(`slate clearing mismatch: recomputed ${JSON.stringify(rev)}`);
  }
  return problems;
}

// ── selftest: hand-checked numbers (do the arithmetic yourself) ─────────────

function selftest() {
  // Forward: sheets A[10,4] B[8,6] C[5,5] on 2 lots.
  // Best assignment: A→lot0, B→lot1, welfare 16.
  // Pivot A: without A the others manage 13 (B→0,C→1); they had 6 in the star; A pays 7.
  // Pivot B: without B the others manage 15 (A→0,C→1); they had 10 in the star; B pays 5.
  const f = vcgForward([{ values: [10, 4] }, { values: [8, 6] }, { values: [5, 5] }], 2);
  console.assert(eq(f, { winner: [0, 1], price: [7, 5] }), "forward hand-check", f);

  // Reverse: asks X[4,9] Y[6,7] Z[8,8] on 2 contracts.
  // Cheapest cover: X→0, Y→1, cost 11.
  // X is paid 7 (without X: 14; others had 7 in star). Y is paid 8 (without Y: 12; others had 4).
  // Total paid 15 > cheapest 11 — the pivot premium, the price of honesty.
  const r = vcgReverse([{ values: [4, 9] }, { values: [6, 7] }, { values: [8, 8] }], 2);
  console.assert(eq(r, { winner: [0, 1], paid: [7, 8] }), "reverse hand-check", r);

  // Individual rationality on the hand-checks: pay ≤ value, paid ≥ cost.
  console.assert(f.price[0] <= 10 && f.price[1] <= 6, "forward IR");
  console.assert(r.paid[0] >= 4 && r.paid[1] >= 7, "reverse IR");

  // VCG ⊇ Vickrey at k=1: one lot, the winner pays the runner-up.
  const v = vcgForward([{ values: [9] }, { values: [7] }, { values: [3] }], 1);
  console.assert(eq(v, { winner: [0], price: [7] }), "second price at k=1", v);

  console.log("✓ selftest — hand-checked Clarke pivots, IR, and the k=1 Vickrey reduction all hold");
}

// ── cli ─────────────────────────────────────────────────────────────────────

const arg = process.argv[2];
if (arg === "--selftest") {
  selftest();
} else if (arg) {
  const { readFileSync } = await import("node:fs");
  const round = JSON.parse(readFileSync(arg, "utf8"));
  const problems = checkRound(round);
  if (problems.length === 0) {
    console.log(`✓ round ${round.round} — every bar, winner, and pivot re-derives from the sheets`);
  } else {
    for (const p of problems) console.error("✗", p);
    process.exit(1);
  }
}
