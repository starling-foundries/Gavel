import { describe, expect, it } from "vitest";
import {
  clearForward,
  clearReverse,
  criticalPrice,
  forwardRegret,
  forwardSurplus,
  reverseRegret,
  reverseSurplus,
  vcgForward,
  vcgReverse,
  type MatrixBid,
} from "./mechanism";
import { mulberry32, uniform } from "./rng";

describe("clearing", () => {
  it("forward: highest wins, pays second-highest", () => {
    const c = clearForward([
      { id: "a", amount: 24 },
      { id: "b", amount: 19 },
      { id: "c", amount: 26 },
    ])!;
    expect(c.winnerId).toBe("c");
    expect(c.price).toBe(24);
  });

  it("reverse: lowest wins, is paid second-lowest", () => {
    const c = clearReverse([
      { id: "a", amount: 48 },
      { id: "b", amount: 52 },
      { id: "c", amount: 61 },
    ])!;
    expect(c.winnerId).toBe("a");
    expect(c.price).toBe(52);
  });

  it("needs competition", () => {
    expect(clearForward([{ id: "a", amount: 10 }])).toBeNull();
    expect(clearReverse([])).toBeNull();
  });
});

describe("truthfulness is dominant (property)", () => {
  const rng = mulberry32(42);

  it("forward: no deviation from your true value ever beats honesty", () => {
    for (let t = 0; t < 500; t++) {
      const trueValue = uniform(rng, 1, 40);
      const rivals = Array.from({ length: 4 }, () => uniform(rng, 1, 40));
      const deviation = uniform(rng, 0, 45);
      expect(forwardRegret(trueValue, deviation, rivals)).toBeGreaterThanOrEqual(0);
      expect(forwardSurplus(trueValue, trueValue, rivals)).toBeGreaterThanOrEqual(0);
    }
  });

  it("reverse: no deviation from your true cost ever beats honesty", () => {
    for (let t = 0; t < 500; t++) {
      const trueCost = uniform(rng, 10, 80);
      const rivals = Array.from({ length: 3 }, () => uniform(rng, 10, 80));
      const deviation = uniform(rng, 5, 90);
      expect(reverseRegret(trueCost, deviation, rivals)).toBeGreaterThanOrEqual(0);
      expect(reverseSurplus(trueCost, trueCost, rivals)).toBeGreaterThanOrEqual(0);
    }
  });

  it("shading really does hurt in the textbook cases", () => {
    // underbid below the top rival → lose value you'd have won
    expect(forwardRegret(26, 20, [24, 19, 13])).toBeCloseTo(2);
    // pad your ask above the lowest rival → lose a profitable contract
    expect(reverseRegret(45, 55, [52, 61])).toBeCloseTo(7);
  });
});

// ── the batch doors ──────────────────────────────────────────────────────────

const randomBids = (rng: ReturnType<typeof mulberry32>, n: number, items: number, lo: number, hi: number): MatrixBid[] =>
  Array.from({ length: n }, (_, i) => ({
    id: `b${i}`,
    values: Array.from({ length: items }, () => uniform(rng, lo, hi)),
  }));

const utilityForward = (awards: ReturnType<typeof vcgForward>, id: string, trueValues: number[]): number => {
  const a = awards.find((w) => w.bidderId === id);
  return a ? trueValues[a.item] - a.price : 0;
};

describe("VCG batch appraisal (forward)", () => {
  it("with one lot it IS the second-price auction (property)", () => {
    const rng = mulberry32(9);
    for (let t = 0; t < 300; t++) {
      const bids = randomBids(rng, 4, 1, 1, 40);
      const single = clearForward(bids.map((b) => ({ id: b.id, amount: b.values[0] })))!;
      const [award] = vcgForward(bids, 1);
      expect(award.bidderId).toBe(single.winnerId);
      expect(award.price).toBeCloseTo(single.price, 9);
    }
  });

  it("hand-checked pivots", () => {
    const bids: MatrixBid[] = [
      { id: "A", values: [10, 2] },
      { id: "B", values: [8, 6] },
      { id: "C", values: [0, 5] },
    ];
    const awards = vcgForward(bids, 2);
    // efficient assignment: A→lot0, B→lot1 (welfare 16)
    expect(awards).toHaveLength(2);
    const byId = Object.fromEntries(awards.map((a) => [a.bidderId, a]));
    expect(byId.A.item).toBe(0);
    expect(byId.B.item).toBe(1);
    // pivots: without A, others manage 13 vs their 6 in-star → A pays 7
    expect(byId.A.price).toBeCloseTo(7);
    // without B, others manage 15 vs their 10 in-star → B pays 5
    expect(byId.B.price).toBeCloseTo(5);
  });

  it("truth is dominant and individually rational (property)", () => {
    const rng = mulberry32(21);
    for (let t = 0; t < 300; t++) {
      const rivals = randomBids(rng, 4, 3, 1, 40);
      const trueValues = Array.from({ length: 3 }, () => uniform(rng, 1, 40));
      const deviation = Array.from({ length: 3 }, () => uniform(rng, 0, 45));
      const honest = vcgForward([...rivals, { id: "you", values: trueValues }], 3);
      const shaded = vcgForward([...rivals, { id: "you", values: deviation }], 3);
      const uHonest = utilityForward(honest, "you", trueValues);
      const uShaded = utilityForward(shaded, "you", trueValues);
      expect(uHonest + 1e-9).toBeGreaterThanOrEqual(uShaded); // no gaming
      expect(uHonest).toBeGreaterThanOrEqual(-1e-9); // truth never loses money
      for (const a of honest) {
        expect(a.price).toBeGreaterThanOrEqual(0);
        const bid = [...rivals, { id: "you", values: trueValues }].find((b) => b.id === a.bidderId)!;
        expect(a.price).toBeLessThanOrEqual(bid.values[a.item] + 1e-9); // never pay above your bid
      }
    }
  });

  it("criticalPrice is the win bar AND the payment (property)", () => {
    const rng = mulberry32(33);
    for (let t = 0; t < 300; t++) {
      const others = randomBids(rng, 4, 3, 1, 40);
      const H = criticalPrice(others, 3, 0);
      const bid = uniform(rng, 0, 45);
      const you: MatrixBid = { id: "you", values: [bid, 0, 0] };
      const award = vcgForward([...others, you], 3).find((a) => a.bidderId === "you");
      if (Math.abs(bid - H) < 1e-6) continue; // knife's edge: tie-break territory
      if (bid > H) {
        expect(award?.item).toBe(0);
        expect(award!.price).toBeCloseTo(H, 6);
      } else {
        expect(award).toBeUndefined();
      }
    }
  });
});

describe("VCG bundle dispersal (reverse)", () => {
  it("with one contract it IS the reverse second-price auction (property)", () => {
    const rng = mulberry32(14);
    for (let t = 0; t < 300; t++) {
      const asks = randomBids(rng, 3, 1, 10, 80);
      const single = clearReverse(asks.map((a) => ({ id: a.id, amount: a.values[0] })))!;
      const [award] = vcgReverse(asks, 1)!;
      expect(award.bidderId).toBe(single.winnerId);
      expect(award.price).toBeCloseTo(single.price, 9);
    }
  });

  it("hand-checked pivots (and the honesty premium)", () => {
    const asks: MatrixBid[] = [
      { id: "X", values: [30, 20] },
      { id: "Y", values: [28, 24] },
      { id: "Z", values: [35, 22] },
    ];
    const awards = vcgReverse(asks, 2)!;
    const byId = Object.fromEntries(awards.map((a) => [a.bidderId, a]));
    // cheapest cover: Y delivers c0 (28), X delivers c1 (20) = 48
    expect(byId.Y.item).toBe(0);
    expect(byId.X.item).toBe(1);
    expect(byId.X.price).toBeCloseTo(22); // without X: 50; others in-star: 28
    expect(byId.Y.price).toBeCloseTo(32); // without Y: 52; others in-star: 20
    // total paid 54 > 48 — the premium is the price of honesty
    expect(byId.X.price + byId.Y.price).toBeGreaterThan(48);
  });

  it("truth is dominant and individually rational (property)", () => {
    const rng = mulberry32(28);
    for (let t = 0; t < 300; t++) {
      const rivals = randomBids(rng, 3, 2, 10, 80);
      const trueCosts = Array.from({ length: 2 }, () => uniform(rng, 10, 80));
      const deviation = Array.from({ length: 2 }, () => uniform(rng, 5, 90));
      const uOf = (reported: number[]): number => {
        const awards = vcgReverse([...rivals, { id: "you", values: reported }], 2)!;
        const a = awards.find((w) => w.bidderId === "you");
        return a ? a.price - trueCosts[a.item] : 0;
      };
      expect(uOf(trueCosts) + 1e-9).toBeGreaterThanOrEqual(uOf(deviation)); // no gaming
      expect(uOf(trueCosts)).toBeGreaterThanOrEqual(-1e-9); // truth never loses money
      for (const a of vcgReverse([...rivals, { id: "you", values: trueCosts }], 2)!) {
        const ask = [...rivals, { id: "you", values: trueCosts }].find((b) => b.id === a.bidderId)!;
        expect(a.price).toBeGreaterThanOrEqual(ask.values[a.item] - 1e-9); // never paid below your ask
      }
    }
  });

  it("needs slack: no prices without more providers than contracts", () => {
    const asks = randomBids(mulberry32(1), 2, 2, 10, 80);
    expect(vcgReverse(asks, 2)).toBeNull();
  });
});
