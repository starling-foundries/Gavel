# Gavel — a self-administering land commons

*Named for Old English **gafol** — rent, tribute. Gavelkind tenure was land
held by paying rent rather than owing feudal service: the Georgist
proposition, eight centuries early. The same word is now the auctioneer's
hammer — the tool that strikes a price. A **burin** cuts the record; a
**gavel** strikes the price.*

**Status: PROPOSAL — big-picture sketch, not accepted. Audience: Cameron first,
then Georgist-literate laymen in broad strokes.**

---

## The one-sentence version

A community puts its land into a machine; the machine discovers what every
parcel's rent is (no assessor), collects it (no collector), and spends it
(no budget fight) — and Burin is what lets the machine know *where*, *when*,
and *who promised what* without trusting anyone.

## The three moving parts

| Part | What it replaces | Built from |
|---|---|---|
| **The Map** | deeds, surveys, the assessor's office | Burin: rHEALPix cells + seals |
| **The Market** | appraisal AND budget negotiation | the Rent Machine's two VCG doors |
| **The Money** | tax collection & disbursement | streamed rent → dividend, optionally in demurrage scrip |

Nobody appraises. Nobody negotiates. Nobody collects. The mechanism *is* the
administration.

---

## Part 1 — The Map: land is a cell, not a deed

A parcel is a set of rHEALPix cells — Burin's equal-area grid, where "the same
ground folds to the same bytes for anyone who runs the rule." A parcel's
identity is the Merkle root of its cells. That root is the token ID of a
**leasehold NFT**.

What this buys:

- **No survey disputes at the protocol layer.** Anyone, offline, can recompute
  which cells a parcel is. Overlap is a Merkle non-membership proof, not a
  lawsuit.
- **Improvements are severed from land by construction.** The NFT is the
  *cell*, i.e. the location. Buildings are recorded separately (see Part 2's
  improvement clause). George's split — tax the site, never the structure —
  is a type distinction in the data model, not a valuation judgment.
- **DGGS aggregation for free** — dashboards, vacancy maps, the whole skyline
  toolchain reads the same cell IDs.

## Part 2 — The Market: the two doors, on a clock

The rentmachine core (`vcgForward`, `vcgReverse`, `criticalPrice`) runs
unattended on an epoch clock. Parcels reprice on a **staggered schedule** —
say each parcel annually, ~1/52 of the registry each week — so the market is
always thin-sliced and liquid, never a big-bang land rush.

### Door ① — intake: rent discovery = mass appraisal

Each week's batch of parcels goes to sealed-bid unit-demand VCG:

1. **Commit.** Bids are Burin seals: `sign(Poseidon(bid‖salt ‖ parcel-cell ‖ time))`
   posted on-chain with a bond. The seal binds the bid to the parcel and to a
   provable *before-the-deadline* moment. No auctioneer to bribe, no
   last-block sniping, no front-running — the chain orders commitments, Burin
   proves their content came first.
2. **Reveal.** Open the commitment or lose the bond. (ZK upgrade: prove
   "my bid ≤ my bond" without revealing the bid until clearing.)
3. **Clear.** Efficient assignment; each winner's price is the Clarke pivot.
   This is the talk's sharpest line, now literal: **the batch clearing is a
   mass appraisal** — a market-truthful land value for every parcel in the
   batch, every week, with no assessor anywhere.

**The keeper's right (security of tenure).** The sitting tenant does not bid.
The auction computes the market's bar for their parcel — `criticalPrice`, the
welfare the batch loses if that parcel vanishes. The tenant keeps the
leasehold by paying that discovered rent for the next epoch. Only if they
decline does the high bidder take over. So the auction sets the *rent*, not
the *occupancy* — you can't be outbid out of your home, you can only decide
the community's price is no longer worth paying. (This is also why sitting
tenants have no incentive to shade: the price is computed from *other
people's* bids, the same bid-independence that makes the dominance strip a
step function.)

**The improvement clause.** Each tenant declares a self-assessed value for
their improvements and pays a small insurance premium on it (this is a
Harberger/COST mechanism applied *only where it's safe* — improvements are
elastic, land is not, so the classic objection to COST doesn't bite). If the
tenant ever declines the discovered rent, the incoming winner must buy the
improvements at the declared value. Declare low → you're cheaply bought out;
declare high → you pay more premium. Honest declarations, no appraiser here
either. The premium doubles as the actual insurance pool.

**Ricardo's margin, rediscovered.** If a parcel draws fewer than two bids and
the tenant walks, its rent decays toward zero. Unwanted land is free land —
the machine literally reproduces the Ricardian margin instead of an assessor
pretending every lot is worth something.

### Door ② — outflow: spending without a budget fight

Rent streams into the treasury contract. Two-tier dispersal:

- **Default: the dividend.** Below a community-set threshold, rent flows
  pro-rata to verified members. No vote needed, ever. This is the floor that
  makes the whole thing legible: *the land pays everyone*.
- **The slate: WHAT vs PRICE, kept separate.** The community proposes and
  ranks outcomes (a values question — token vote, quadratic vote, or a show
  of hands at a meeting; the protocol doesn't care). The **reverse VCG
  bundle auction** then procures the top of the slate: cheapest full cover,
  each provider paid their pivot. The room picks WHAT; the auction only
  discovers PRICES. The pivot premium — winners paid above their asks — is
  budgeted from rent surplus and *named on the dashboard*: the price of
  honesty.
- **Delivery is proven, not reported.** Providers get paid when they post
  Burin seals witnessing the outcome *at the cell, at the time* — surveyor
  attestations, sealed photos, "at least K cells improved" ZK proofs. Burin
  closes the physical-world oracle problem the same way it opened the bids.

And the loop closes exactly as in the rentmachine: delivered outcomes raise
nearby bids at Door ①, next epoch's discovered rents rise, the community
recaptures the value it created. Henry George, running visibly.

## Part 3 — The Money: the Wörgl callback made structural

Minimum viable version: rent and dividend denominated in any stablecoin;
skip this part entirely on day one.

The full version is the Gesell–George weld:

- The dividend is paid in **scrip that carries demurrage** (a slow decay,
  Wörgl's stamp made automatic).
- Rent at Door ① is payable **only in scrip** (tax-driven money — the rent
  obligation is what backs it).
- So: rent → treasury → dividend in scrip → scrip circulates (hoarding it
  costs you, per Gesell) → rent must be paid in scrip → back to the treasury.

One loop taxes the holding of land and the holding of money with the same
gesture. Last year's talk and this year's talk become one machine.

---

## Where Burin is load-bearing (the "nightmare" fixes)

The user's framing: *many auctions are a nightmare without either private
disclosure or perfect timekeeping.* Concretely:

| Auction failure | Burin primitive that kills it |
|---|---|
| Auctioneer peeks / front-runs sealed bids | commit-reveal seals; ZK partial disclosure |
| "My bid was in before the deadline" disputes | signed time-binding, verifiable offline |
| Which land is even being auctioned | deterministic cell identity, same bytes for everyone |
| Provider claims delivery, treasury can't verify | location+time delivery seals, K-cells ZK proofs |
| Sybil bidders distort pivots | bids bound to attested keys + bonds |
| Connectivity-poor communities | seals degrade to "24 spoken words or a printed card" |

The chain contributes exactly three things Burin deliberately doesn't:
**ordering** (epochs, deadlines), **escrow** (bonds, rent streams, treasury),
and **settlement** (the NFT registry, the scrip). Everything cryptographic
about land, time, and honesty lives in Burin and verifies offline.

## Honest failure modes (for Cameron, not the boomers)

1. **VCG collusion / false-name bids.** VCG is famously fragile here
   (Yokoo). Mitigations: unit demand + small batches (limits false-name
   gains), bonded identity-bound bids, full post-reveal transparency (rings
   are visible in the bid record). Not solved — bounded.
2. **Thin markets.** No second bidder → no price discovery. The decay rule
   handles the empty case honestly; a lone-bidder case can fall back to
   last-epoch rent with the demurrage escalator. Alternative fallback:
   Harberger self-assessment for the land too — but that reintroduces
   self-appraisal of the inelastic asset, so prefer decay.
3. **Reverse-door budget imbalance.** Pivot payments can exceed the cheapest
   cover; the premium must be pre-funded from rent. Already handled in the
   rentmachine (treasury saves for the full bundle); the contract inherits
   the same rule.
4. **The WHAT is irreducibly political.** The protocol shrinks the political
   surface to slate-ranking; it cannot delete it. The dividend default is
   the pressure valve — when politics stalls, the land still pays everyone.
5. **Meatspace title.** The protocol governs leaseholds; something must hold
   fee-simple title under real law.

## Adoption path: you don't need a state

This is the "just turn it on" story. A **community land trust** (or any
landholding entity — a church, a co-op, a network-state parcel) already holds
title and already struggles with exactly these three admin burdens:
appraisal, rent-setting, and spending fights. Gavel is a deployable
contract set + a Burin verifier: the trust maps its parcels to cells, mints
the leasehold NFTs to current occupants, sets the epoch length and dividend
threshold, and turns it on. Georgism at the scale of one block, growing by
federation rather than legislation.

For the boomer one-pager: **"a community land trust that runs itself."**

## What exists vs what's new

| Piece | Status |
|---|---|
| Two-door VCG math, truthfulness as tested property | ✅ `rentmachine/src/sim/mechanism.ts` |
| Cell identity, seals, ZK disclosure, Merkle coverage | ✅ Burin (Python, source-available) |
| Epoch clock, bonds, escrow, NFT registry, scrip | ❌ the contract layer (new) |
| Keeper's right + improvement clause | ❌ new mechanism design (needs its own property tests) |
| Delivery-seal oracle flow | ❌ new (thin: verify a Burin seal on-chain or via optimistic challenge) |

## Prior art to cite (and differ from)

- **Harberger / COST / SALSA** (Posner & Weyl, *Radical Markets*): continuous
  self-assessment + forced sale. Gavel uses it *only for improvements*;
  for land it uses periodic VCG discovery, which needs no self-assessment
  and preserves tenure via the keeper's right.
- **Partial common ownership NFTs** (Wildcards, PCO art): the leasehold-NFT
  shape, but Harberger-priced; ours is auction-priced.
- **Quadratic funding** (clr.fund): an alternative Door ② for the WHAT;
  compatible — QF picks the slate, VCG procures it.
- **Wörgl / Gesell**: the scrip loop; **George**: everything else.

## Open questions (DECIDE-level, for the human)

1. Epoch length and stagger — annual per parcel feels right; what's the
   minimum that doesn't exhaust bidders?
2. Scrip in v1, or stablecoin first and scrip as the season-2 reveal?
3. Membership/identity for the dividend — attested keys are Burin-native,
   but who attests the attesters in a small trust?
4. Should the keeper's right price be `criticalPrice` exactly, or a damped
   fraction (e.g. 80%) to add tenure hysteresis?
5. Target chain / no chain at all? (Burin is chain-agnostic; a small trust
   could run the "chain" as a signed append-only log it publishes.)
