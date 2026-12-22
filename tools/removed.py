"""Materials taken out of the game, and the "1 in X" each had.

Request, after the Meshy slabs' first contact sheets: "Remove coral
mosstone ball lightning cold iron black opal wyvernscale cluster serpant
scale labrodite frostbirch", then "Drop those from the game".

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
}
