"""Materials taken out of the game, and the "1 in X" each had.

Request, after the Meshy slabs' first contact sheets: "Remove coral
mosstone ball lightning cold iron black opal wyvernscale cluster serpant
scale labrodite frostbirch", then "Drop those from the game".

Then, after Roblox flagged Pitless Peach Stone's cube image (see
docs/expansion.md, "A slab image flagged by Roblox"), the six materials
whose looks were replaced for it: "remove the replaced materials as well".

They are gone from Shared.Config (so from rolls, the stash, builds and
every menu) and from the looks upload.py writes. A saved profile that holds
one drops it on load (PlayerData keeps known materials only; a hammer slot
that held one comes back empty). tools/write_config.py and
tools/add_materials.py leave them out when they write Config, and keep
their numbers taken, so a rerun hands no one else different odds.
"""

REMOVED: dict[str, float] = {
    "mossstone": 36,
    "coral": 50,
    "blackopal": 1200,
    "frostbirch": 2060,
    "coldiron": 2450,
    "cluster": 2500,
    "wyvernscale": 2600,
    "serpentscale": 2700,
    "labradorite": 3100,
    "balllightning": 8100,
    "secretshell": 5_929_000_000,
    "namelesscoral": 6_822_000_000,
    "horizonfire": 8_504_000_000,
    "pitlesspeachstone": 19_530_000_000,
    "storyegg": 22_470_000_000,
    "fablefur": 34_230_000_000,
}
