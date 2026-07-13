# The specimen, performed live

One parcel, three beats, ~4 minutes. Terminal fullscreen, biggest font it
has, `cd ~/code/Burin` first. Everything below is rehearsed against the
committed artifacts in this directory — no network, no server, no luck.

The seal on the deck slide and the printed cards IS this seal:
2600 Brush (parcel 01003806-13), 5 cells at res 11, district Q·3·3·8·4·2,
root `15fc1209…2beab186`.

## Beat 1 — verify (10 seconds)

```bash
uv run python -m burin.kernel verify --seal path/to/gavel/specimen/seal.json
```

`✓ seal — signature ✓ composite ✓` — no server was consulted; the laptop
recomputed the mark from the rule. Anyone in this room could run the same
line and get the same bytes.

## Beat 2 — the room carries a land claim by voice (2 minutes)

Hand the printed card (`card.html`, printed beforehand) to someone across
the room. Have them READ the 24 words aloud; type or paste them back:

```bash
uv run python -m burin.kernel words --seal path/to/gavel/specimen/seal.json \
    --from "bracket table promote length venture silk shed matrix uniform behave crystal plastic craft lock bring faculty olive judge antique spend search feature nominee swear"
```

`✓ spoken words match the seal's composite` — a claim about 2600 Brush
Street just crossed the room by voice and verified offline. That's the
"degrades to paper" law, performed.

Then the mishear: change ONE word (the rehearsed one: `bracket` → `basket`)
and run it again —

`✗ checksum mismatch — a word was misheard or mistyped`

The paper layer rejects lies too.

## Beat 3 — the lying auctioneer (1 minute)

`fraud/seal_lie.json` is the same signer telling a second, different story
about the same parcel in the same epoch (one cell quietly dropped):

```bash
uv run python -m burin.kernel detect-fraud \
    path/to/gavel/specimen/seal.json \
    path/to/gavel/specimen/fraud/seal_lie.json
```

`✗ FRAUD PROVEN — equivocation · two seals from one signer contradict; the
contradiction is itself the proof (no consensus, no trusted clock). Revoke
this signer locally — a memory, not an authority.`

Read the kernel's words verbatim — they're better than anything you'd
write. This is what "why trust the auctioneer?" gets as an answer: you
don't; you catch him with his own signatures.

## Rebuilding from scratch (not needed for the show)

`seal_brush.py` extracts and seals the parcel; `cells.json`, `me.json`
(demo software key), `ledger.json`, `seal.json` are its CLI-made artifacts.
The fraud twin: same key, fresh ledger, `fraud/cells_lie.json`.
