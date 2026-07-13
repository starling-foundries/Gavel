// The three implementations must be one mechanism.
//
// sim/mechanism.ts is the tested reference (recursive search).
// transcripts/verify.mjs is the transcript checker AND the executable twin of
// contracts/Mechanism.sol (both use the same odometer enumeration).
// This file pins the twin to the reference on random instances, so a green
// run here is evidence for the Solidity port too.
//
// Values are random floats — ties have measure zero, so tie-breaking order
// (which legitimately differs between recursion and odometer) never bites.

import { describe, expect, it } from "vitest";
import { criticalPrice, vcgForward, vcgReverse, type MatrixBid } from "./mechanism";
import {
  criticalPrice as jsCriticalPrice,
  vcgForward as jsVcgForward,
  vcgReverse as jsVcgReverse,
} from "../transcripts/verify.mjs";
import { mulberry32, uniform } from "./rng";

const rand = mulberry32(0xd06f00d);

function randomSheets(n: number, k: number): MatrixBid[] {
  return Array.from({ length: n }, (_, i) => ({
    id: `b${i}`,
    values: Array.from({ length: k }, () => uniform(rand, 1, 100)),
  }));
}

describe("parity: odometer twin ≡ recursive reference", () => {
  it("vcgForward agrees on 200 random batches", () => {
    for (let t = 0; t < 200; t++) {
      const k = 1 + Math.floor(uniform(rand, 0, 3)); // 1..3 items
      const n = k + 1 + Math.floor(uniform(rand, 0, 4)); // up to 8 sheets
      const sheets = randomSheets(n, k);
      const ref = vcgForward(sheets, k);
      const twin = jsVcgForward(sheets.map((s) => ({ values: s.values })), k);
      for (let item = 0; item < k; item++) {
        const refAward = ref.find((a) => a.item === item);
        const w = twin.winner[item];
        if (refAward === undefined) {
          expect(w).toBe(-1);
        } else {
          expect(sheets[w].id).toBe(refAward.bidderId);
          expect(twin.price[item]).toBeCloseTo(refAward.price, 9);
        }
      }
    }
  });

  it("vcgReverse agrees on 200 random bundles", () => {
    for (let t = 0; t < 200; t++) {
      const k = 1 + Math.floor(uniform(rand, 0, 3));
      const n = k + 1 + Math.floor(uniform(rand, 0, 4));
      const asks = randomSheets(n, k);
      const ref = vcgReverse(asks, k);
      const twin = jsVcgReverse(asks.map((s) => ({ values: s.values })), k);
      expect(ref).not.toBeNull();
      expect(twin).not.toBeNull();
      for (let item = 0; item < k; item++) {
        const refAward = ref!.find((a) => a.item === item)!;
        expect(asks[twin!.winner[item]].id).toBe(refAward.bidderId);
        expect(twin!.paid[item]).toBeCloseTo(refAward.price, 9);
      }
    }
  });

  it("criticalPrice agrees on 200 random bars", () => {
    for (let t = 0; t < 200; t++) {
      const k = 1 + Math.floor(uniform(rand, 0, 3));
      const n = 2 + Math.floor(uniform(rand, 0, 5));
      const sheets = randomSheets(n, k);
      const item = Math.floor(uniform(rand, 0, k));
      const ref = criticalPrice(sheets, k, item);
      const twin = jsCriticalPrice(sheets.map((s) => ({ values: s.values })), k, item);
      expect(twin).toBeCloseTo(ref, 9);
    }
  });
});
