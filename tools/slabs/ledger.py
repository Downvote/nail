"""Write a JSON ledger (fit.json, slabs.json, parts.json) without losing
what another tool wrote to it meanwhile.

meshy_fit.py, derive_looks.py and meshy_looks.py each used to read a ledger
when they started and write it back whole when they finished; two of them
running at once (a tray being fitted while recolours were derived) lost the
other's entries. merge() reads the file as it is now, sets only the given
entries and replaces the file in one step.
"""

from __future__ import annotations

import json
import os
from pathlib import Path


def merge(path: Path, updates: dict, *, sort_keys: bool = True) -> dict:
    """Set `updates` in the ledger at `path` as it is now; return the whole ledger."""
    current = json.loads(path.read_text()) if path.exists() else {}
    current.update(updates)
    if sort_keys:
        current = dict(sorted(current.items()))
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    tmp.write_text(json.dumps(current, indent=1) + "\n")
    os.replace(tmp, path)
    return current
