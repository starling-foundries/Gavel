"""The script that produced this specimen: one real Burin seal over the real
2600 Brush St parcel (Detroit parcel 01003806-13 — bought $330k in 2014,
land since valued at $4.0M, twelve years idle).

Run from a Burin checkout (github.com/starling-foundries/Burin):

    uv run python path/to/gavel/specimen/seal_brush.py path/to/parcel.json

where parcel.json is {"parcel_id": ..., "address": ..., "wkt": "<WGS84 WKT>"}.
The original parcel geometry came from the City of Detroit's public
parcel_file_current layer. The committed artifacts alongside this script
(seal.json, cells.json, brush_seal.json) are the original run's outputs;
verify them without re-running anything:

    uv run python -m burin.kernel verify --seal specimen/seal.json
"""
import json
import sys
import time

from shapely import wkt as shapely_wkt

from burin.coverage import fingerprint_polygon_hex, nuniq_to_suid, polyfill
from burin.kernel import Identity, make_seal, verify_seal
from burin.kernel.words import to_words

spec = json.load(open(sys.argv[1]))
poly = shapely_wkt.loads(spec["wkt"])

# find a resolution where the parcel is a handful of cells
res, cells = 8, []
for res in range(8, 18):
    cells = polyfill(poly, res)
    if len(cells) >= 4:
        break
print("resolution", res, "cells", len(cells))
suids = [nuniq_to_suid(int(k)) for k in cells]
print("first cells:", suids[:4])

fp_hex = fingerprint_polygon_hex(poly, resolution=res)
print("fingerprint", fp_hex)

# coarse containing cell (privacy: the seal names the district, not the parcel)
coarse = tuple(suids[0][:6])
print("coarse cell", coarse)

me = Identity.generate()  # demo software key; production wants attested hardware
t_us = int(time.time() * 1_000_000)
seal = make_seal(me, commitment=bytes.fromhex(fp_hex), cell=coarse, time_us=t_us)
v = verify_seal(seal)
print("verify ok:", v.ok)

words = to_words(seal.composite)
print("words:", " ".join(words))

json.dump(
    {
        "parcel_id": spec["parcel_id"],
        "address": spec["address"],
        "resolution": res,
        "n_cells": int(len(cells)),
        "coarse_cell": list(coarse),
        "fingerprint": fp_hex,
        "time_us": t_us,
        "verified": bool(v.ok),
        "words": words,
    },
    open("parcel_seal.json", "w"),
    indent=2,
)
print("saved parcel_seal.json")
