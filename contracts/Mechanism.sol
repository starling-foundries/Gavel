// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Mechanism — the two doors, as pure functions.
///
/// This library is a line-for-line mirror of `sim/mechanism.ts`, the tested
/// reference (truthfulness, IR, VCG⊇Vickrey, and hand-checked Clarke pivots
/// are properties in `sim/mechanism.test.ts`). Read that file first; this one
/// exists so the same math can clear on-chain.
///
/// Forward (intake):  sealed sheets to USE land. The efficient assignment
///                    wins; each winner pays the Clarke pivot — the welfare
///                    everyone else loses because the winner exists.
/// Reverse (outflow): sealed sheets to DELIVER outcomes. The cheapest full
///                    cover wins; each winner is PAID their pivot.
///
/// Toy scale by design: assignments are found by exhaustive enumeration,
/// exactly like the TS reference. Gas is O((bidders+1)^items). The guards
/// below cap it at a few thousand iterations. At real scale you do NOT run
/// this on-chain — you clear off-chain and verify optimistically (anyone may
/// post a better assignment during a challenge window; welfare is additive,
/// so fraud is one comparison) or with a validity proof. The math stays this.
library Mechanism {
    uint256 internal constant NONE = type(uint256).max;

    /// One bidder's sealed sheet: one value (forward) or cost (reverse) per
    /// item in the batch.
    struct Sheet {
        uint256[] values;
    }

    error ToyScaleExceeded();
    error NeedSlack(); // reverse door: need strictly more providers than items

    // ── forward door ────────────────────────────────────────────────────────

    /// Max-welfare partial assignment of the items in `mask` (bit i = item i):
    /// each item to at most one sheet, each sheet to at most one item.
    /// Mirrors `bestAssignment` in the TS reference. Ties keep the earliest
    /// enumeration — a canonical order production code must pin down explicitly.
    function bestAssignment(Sheet[] memory sheets, uint256 nItems, uint256 mask)
        internal
        pure
        returns (uint256 bestTotal, uint256[] memory bestChoice)
    {
        uint256 b = sheets.length;
        if (b > 8 || nItems > 4) revert ToyScaleExceeded();

        // the masked item indices, densely packed
        uint256[] memory items = _maskedItems(nItems, mask);
        uint256 k = items.length;

        bestChoice = new uint256[](nItems);
        for (uint256 i = 0; i < nItems; i++) bestChoice[i] = NONE;

        uint256 combos = (b + 1) ** k; // digit b means "unassigned"
        for (uint256 c = 0; c < combos; c++) {
            uint256 total = 0;
            uint256 used = 0; // bitmask of sheets already assigned
            uint256 rem = c;
            bool ok = true;
            for (uint256 j = 0; j < k; j++) {
                uint256 digit = rem % (b + 1);
                rem /= (b + 1);
                if (digit == b) continue; // item goes unassigned
                if (used & (1 << digit) != 0) { ok = false; break; }
                used |= (1 << digit);
                total += sheets[digit].values[items[j]];
            }
            if (!ok || total <= bestTotal) continue; // empty assignment is the initialized default
            bestTotal = total;
            for (uint256 i = 0; i < nItems; i++) bestChoice[i] = NONE;
            rem = c;
            for (uint256 j = 0; j < k; j++) {
                uint256 digit = rem % (b + 1);
                rem /= (b + 1);
                if (digit != b) bestChoice[items[j]] = digit;
            }
        }
    }

    /// Intake door, batch form: efficient assignment + Clarke pivots.
    /// Mirrors `vcgForward`. Returns, per item, the winning sheet index (or
    /// NONE) and the price that winner pays. A winner's own sheet never moves
    /// their own price — that is the whole point.
    function vcgForward(Sheet[] memory sheets, uint256 nItems)
        internal
        pure
        returns (uint256[] memory winner, uint256[] memory price)
    {
        uint256 all = (1 << nItems) - 1;
        (uint256 starTotal, uint256[] memory choice) = bestAssignment(sheets, nItems, all);
        winner = choice;
        price = new uint256[](nItems);
        for (uint256 item = 0; item < nItems; item++) {
            uint256 w = choice[item];
            if (w == NONE) continue;
            (uint256 withoutMe,) = bestAssignment(_without(sheets, w), nItems, all);
            uint256 othersInStar = starTotal - sheets[w].values[item];
            price[item] = withoutMe > othersInStar ? withoutMe - othersInStar : 0;
        }
    }

    /// The market's bar for one item, computed from everyone else's sheets:
    /// the welfare the batch loses if that item vanishes. Mirrors
    /// `criticalPrice`. This is the keeper's rent — set by everyone except
    /// the keeper.
    function criticalPrice(Sheet[] memory others, uint256 nItems, uint256 item)
        internal
        pure
        returns (uint256)
    {
        uint256 all = (1 << nItems) - 1;
        (uint256 withItem,) = bestAssignment(others, nItems, all);
        (uint256 withoutItem,) = bestAssignment(others, nItems, all & ~(1 << item));
        return withItem > withoutItem ? withItem - withoutItem : 0;
    }

    // ── reverse door ────────────────────────────────────────────────────────

    /// Min-cost FULL cover: every item delivered by a distinct provider.
    /// Mirrors `cheapestCover`.
    function cheapestCover(Sheet[] memory asks, uint256 nItems)
        internal
        pure
        returns (uint256 bestTotal, uint256[] memory bestChoice)
    {
        uint256 b = asks.length;
        if (b > 8 || nItems > 4) revert ToyScaleExceeded();
        if (b < nItems) revert NeedSlack();

        bestTotal = type(uint256).max;
        bestChoice = new uint256[](nItems);

        uint256 combos = b ** nItems;
        for (uint256 c = 0; c < combos; c++) {
            uint256 total = 0;
            uint256 used = 0;
            uint256 rem = c;
            bool ok = true;
            for (uint256 j = 0; j < nItems; j++) {
                uint256 digit = rem % b;
                rem /= b;
                if (used & (1 << digit) != 0) { ok = false; break; }
                used |= (1 << digit);
                total += asks[digit].values[j];
            }
            if (!ok) continue;
            if (total < bestTotal) {
                bestTotal = total;
                rem = c;
                for (uint256 j = 0; j < nItems; j++) {
                    bestChoice[j] = rem % b;
                    rem /= b;
                }
            }
        }
    }

    /// Outflow door, bundle form: cheapest full cover + Clarke pivots, each
    /// winner PAID their pivot (what delivery would cost extra without them).
    /// Mirrors `vcgReverse`; the sum paid can exceed the cheapest cover —
    /// that premium is the price of honesty, and the treasury must hold it.
    /// Requires strictly more providers than items, as in the reference.
    function vcgReverse(Sheet[] memory asks, uint256 nItems)
        internal
        pure
        returns (uint256[] memory winner, uint256[] memory paid)
    {
        if (asks.length <= nItems) revert NeedSlack();
        (uint256 starTotal, uint256[] memory choice) = cheapestCover(asks, nItems);
        winner = choice;
        paid = new uint256[](nItems);
        for (uint256 item = 0; item < nItems; item++) {
            uint256 w = choice[item];
            (uint256 withoutMe,) = cheapestCover(_without(asks, w), nItems);
            uint256 othersInStar = starTotal - asks[w].values[item];
            paid[item] = withoutMe - othersInStar;
        }
    }

    // ── internals ───────────────────────────────────────────────────────────

    function _maskedItems(uint256 nItems, uint256 mask) private pure returns (uint256[] memory items) {
        uint256 k = 0;
        for (uint256 i = 0; i < nItems; i++) if (mask & (1 << i) != 0) k++;
        items = new uint256[](k);
        uint256 j = 0;
        for (uint256 i = 0; i < nItems; i++) if (mask & (1 << i) != 0) items[j++] = i;
    }

    function _without(Sheet[] memory sheets, uint256 drop) private pure returns (Sheet[] memory out) {
        out = new Sheet[](sheets.length - 1);
        uint256 j = 0;
        for (uint256 i = 0; i < sheets.length; i++) {
            if (i == drop) continue;
            out[j++] = sheets[i];
        }
    }
}
