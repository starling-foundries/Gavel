# The round transcript

One JSON file per epoch. This is Gavel v0's entire trust story: the
mechanism is a pure function, so publishing its inputs *is* publishing its
outputs — anyone can re-derive every number with `node verify.mjs
rounds/NNNN.json`. A steward who publishes transcripts can be checked; one
who alters history equivocates against their own published record (and if
bids were committed as Burin seals, the equivocation is itself a portable
fraud proof). Accountability without consensus.

```jsonc
{
  "round": 1,
  "batch": {
    "parcels": ["parcel-07", "..."],      // this epoch's slice of the register
    "sheets": [                            // revealed bids, arrival order
      { "bidder": "the-baker", "values": [41, 12, 8] }   // one value per parcel
    ]
  },
  "clearing": {
    "bar":    [41, 24, 15],   // criticalPrice per parcel — the keeper's rent,
                              // computed from everyone's sheets but the keeper's
    "winner": [0, 3, 2],      // VCG assignment (sheet index, -1 = unassigned) —
                              // takes over only if the keeper declines the bar
    "pivot":  [38, 23, 14]    // what each winner pays: the Clarke pivot
  },
  "slate": {                   // door ② when the treasury fires (optional)
    "items": ["repair-the-footbridge", "light-the-square"],
    "asks":  [ { "provider": "north-crew", "values": [30, 44] } ],
    "winner": [0, 1],
    "paid":   [42, 47],       // pivots — providers are paid ABOVE their asks
    "cheapest": 70,           // the cheapest cover, for contrast
    "totalPaid": 89           // the difference is the price of honesty
  }
}
```

Extensions a real deployment adds (kept out of v0 for legibility):
commit hashes / Burin seal references per sheet (proving bids preceded the
deadline), keeper decisions (kept vs. walked, buyouts), treasury balances,
and the dividend line. Add fields freely — `verify.mjs` checks the clearing
math and ignores what it doesn't know.
