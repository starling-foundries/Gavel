// The mechanism — one auction, two doors.
//
// Forward (intake):  bidders compete to USE the land. Highest bid wins,
//                    pays the SECOND-highest. That payment is the land rent.
// Reverse (outflow): providers compete to DELIVER an outcome. Lowest ask wins,
//                    is PAID the SECOND-lowest. That payment is the price.
//
// Same math, mirrored. In both directions, reporting your true value/cost is
// a dominant strategy — proven in mechanism.test.ts as a property, not a claim.
//
// The single-item clears below are the k=1 special case of the batch VCG
// further down (the audience's chosen upgrade): whole batches of lots appraised
// at once, whole bundles of outcomes procured at once, each winner paying (or
// paid) the Clarke pivot — the cost their existence imposes on everyone else.

export interface Offer {
  id: string;
  amount: number; // $k
}

export interface Clearing {
  winnerId: string;
  /** What the winner pays (forward) or is paid (reverse) — the 2nd price. */
  price: number;
}

/** Intake door: highest bidder wins the parcel, pays the runner-up's bid. */
export function clearForward(bids: Offer[]): Clearing | null {
  if (bids.length < 2) return null; // no competition, no price discovery
  const sorted = [...bids].sort((a, b) => b.amount - a.amount || a.id.localeCompare(b.id));
  return { winnerId: sorted[0].id, price: sorted[1].amount };
}

/** Outflow door: lowest asker wins the contract, is paid the runner-up's ask. */
export function clearReverse(asks: Offer[]): Clearing | null {
  if (asks.length < 2) return null;
  const sorted = [...asks].sort((a, b) => a.amount - b.amount || a.id.localeCompare(b.id));
  return { winnerId: sorted[0].id, price: sorted[1].amount };
}

/**
 * Your surplus at the intake, given your true use-value, the bid you actually
 * placed, and everyone else's bids. Win → pay the highest rival bid.
 * (Ties resolve against you — the conservative reading.)
 */
export function forwardSurplus(trueValue: number, yourBid: number, rivals: number[]): number {
  const top = Math.max(...rivals);
  return yourBid > top ? trueValue - top : 0;
}

/**
 * Your surplus at the outflow, given your true delivery cost, the ask you
 * placed, and everyone else's asks. Win → be paid the lowest rival ask.
 */
export function reverseSurplus(trueCost: number, yourAsk: number, rivals: number[]): number {
  const low = Math.min(...rivals);
  return yourAsk < low ? low - trueCost : 0;
}

/** How much honesty would have earned you beyond what your actual offer did. */
export function forwardRegret(trueValue: number, yourBid: number, rivals: number[]): number {
  return forwardSurplus(trueValue, trueValue, rivals) - forwardSurplus(trueValue, yourBid, rivals);
}

export function reverseRegret(trueCost: number, yourAsk: number, rivals: number[]): number {
  return reverseSurplus(trueCost, trueCost, rivals) - reverseSurplus(trueCost, yourAsk, rivals);
}

// ── VCG: the same two doors, whole batches at a time ────────────────────────
//
// Forward (batch appraisal): a batch of lots up simultaneously. Each bidder
// submits a value per lot and can win at most one (unit demand). The machine
// picks the assignment that maximizes total value; each winner pays the
// Clarke pivot — the welfare the rest of the room loses because they exist.
// With one lot this IS the second-price auction (tested as a property).
//
// Reverse (bundle dispersal): mirrored. Providers ask per contract, each can
// deliver at most one; the machine finds the cheapest way to deliver the
// whole bundle; each winner is PAID their pivot — what delivery would cost
// extra if they didn't exist. Note the sum paid can exceed the cheapest
// cover: that premium is the price of honesty.
//
// Toy scale (≤6 bidders × ≤3 items) → solved exactly by enumeration.

export interface MatrixBid {
  id: string;
  /** One value (forward) or cost (reverse) per item in the batch, $k. */
  values: number[];
}

export interface Award {
  bidderId: string;
  item: number; // index into the batch
  price: number; // pays (forward) / is paid (reverse) — the Clarke pivot
}

/** Max-welfare partial assignment: each item to at most one bidder, each
 *  bidder at most one of `items` (indices into the value vectors). */
function bestAssignment(bids: MatrixBid[], items: number[]): { total: number; choice: (number | null)[] } {
  let best = { total: 0, choice: items.map(() => null) as (number | null)[] };
  const used = new Array(bids.length).fill(false);
  const choice: (number | null)[] = items.map(() => null);
  const walk = (k: number, total: number): void => {
    if (k === items.length) {
      if (total > best.total) best = { total, choice: [...choice] };
      return;
    }
    walk(k + 1, total); // the item can go unassigned
    for (let b = 0; b < bids.length; b++) {
      if (used[b]) continue;
      used[b] = true;
      choice[k] = b;
      walk(k + 1, total + bids[b].values[items[k]]);
      used[b] = false;
      choice[k] = null;
    }
  };
  walk(0, 0);
  return best;
}

/** Min-cost FULL cover: every item delivered by a distinct provider.
 *  Returns Infinity total when there aren't enough providers. */
function cheapestCover(asks: MatrixBid[], items: number[]): { total: number; choice: number[] } {
  let best = { total: Infinity, choice: [] as number[] };
  const used = new Array(asks.length).fill(false);
  const choice: number[] = items.map(() => -1);
  const walk = (k: number, total: number): void => {
    if (total >= best.total) return;
    if (k === items.length) {
      best = { total, choice: [...choice] };
      return;
    }
    for (let a = 0; a < asks.length; a++) {
      if (used[a]) continue;
      used[a] = true;
      choice[k] = a;
      walk(k + 1, total + asks[a].values[items[k]]);
      used[a] = false;
    }
  };
  walk(0, 0);
  return best;
}

const allItems = (n: number): number[] => Array.from({ length: n }, (_, i) => i);

/** Intake door, batch form: efficient assignment + Clarke pivot payments. */
export function vcgForward(bids: MatrixBid[], nItems: number): Award[] {
  const items = allItems(nItems);
  const star = bestAssignment(bids, items);
  const awards: Award[] = [];
  for (let k = 0; k < nItems; k++) {
    const b = star.choice[k];
    if (b === null) continue;
    const others = bids.filter((_, i) => i !== b);
    const withoutMe = bestAssignment(others, items).total;
    const othersInStar = star.total - bids[b].values[k];
    awards.push({ bidderId: bids[b].id, item: k, price: Math.max(0, withoutMe - othersInStar) });
  }
  return awards;
}

/** Outflow door, bundle form: cheapest full cover + Clarke pivot payments.
 *  Null when there's no slack (need strictly more providers than contracts,
 *  or removing a winner would leave the bundle undeliverable). */
export function vcgReverse(asks: MatrixBid[], nItems: number): Award[] | null {
  if (asks.length <= nItems) return null;
  const items = allItems(nItems);
  const star = cheapestCover(asks, items);
  const awards: Award[] = [];
  for (let k = 0; k < nItems; k++) {
    const a = star.choice[k];
    const others = asks.filter((_, i) => i !== a);
    const withoutMe = cheapestCover(others, items).total;
    const othersInStar = star.total - asks[a].values[k];
    awards.push({ bidderId: asks[a].id, item: k, price: withoutMe - othersInStar });
  }
  return awards;
}

/**
 * The market's bar for one item, from everyone else's sheets: what the batch
 * welfare loses if that item vanishes. A unit-demand bid on the item wins iff
 * it clears this bar — and this bar is exactly what the winner then pays, so
 * your own bid never moves your price. That's why the dominance picture is
 * still a step function under VCG.
 */
export function criticalPrice(others: MatrixBid[], nItems: number, item: number): number {
  const withItem = bestAssignment(others, allItems(nItems)).total;
  const withoutItem = bestAssignment(others, allItems(nItems).filter((i) => i !== item)).total;
  return Math.max(0, withItem - withoutItem);
}
