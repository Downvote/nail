"""How long a hammer takes to find a material rarer than itself.

For hammers of 1 in X, the average number of materials a run breaks before
the first one rarer than X comes up, from the luck formula in
Shared.Logic.Run (Run.luck) and its constants in Shared.Config, beside a
plain hammer's (the starter's). Used to tune LUCK_KNEE, LUCK_KNEE_EXP and
LUCK_PAST_KNEE.

    python3 -I tools/luck.py
"""

from __future__ import annotations

import math
import re
from pathlib import Path

CONFIG = Path(__file__).resolve().parents[1] / "src" / "shared" / "Config.luau"


def constant(src: str, name: str) -> float:
    return float(re.search(rf"^Config\.{name} = ([0-9.]+)", src, re.M).group(1))


def main() -> None:
    src = CONFIG.read_text()
    k = {n: constant(src, n) for n in ("LUCK_PER_BREAK", "LUCK_REACH", "LUCK_REACH_BREAKS", "LUCK_KNEE",
                                       "LUCK_KNEE_EXP", "LUCK_PAST_KNEE", "HAMMER_LUCK_EXP")}
    spec = src[src.index("local MATERIAL_SPECS"):]
    chances = sorted(float(c.replace("_", "")) for c in re.findall(r'm\(\s*"\w+",\s*"[^"]*",\s*([0-9_.e]+),', spec))

    def luck(X: float, n: int) -> float:
        climb = 1 + k["LUCK_PER_BREAK"] * X ** k["HAMMER_LUCK_EXP"] * n
        if X > 1:
            knee = max(1.0, X / (k["LUCK_KNEE"] * math.log10(X) ** k["LUCK_KNEE_EXP"]))
            share = min(1.0, n / k["LUCK_REACH_BREAKS"])
            climb = max(climb, min(knee, (k["LUCK_REACH"] * X) ** share))
            if climb > knee:
                climb = knee * (climb / knee) ** k["LUCK_PAST_KNEE"]
        return max(climb, 1 + k["LUCK_PER_BREAK"] * n)

    def wait(X: float, plain: bool) -> float:
        above = next((c for c in chances if c > X), None)
        if above is None:
            return math.inf
        alive, total = 1.0, 0.0
        for n in range(100000):
            total += alive
            p = (1 + k["LUCK_PER_BREAK"] * n) if plain else luck(X, n)
            alive *= 1 - min(1.0, p / above)
            if alive < 1e-6:
                break
        return total

    print("hammer 1 in X: materials broken before the first rarer than X (its own / a plain hammer's)")
    for X in (4, 10, 30, 100, 1e3, 1e4, 1e5, 1e6, 1e7):
        print(f"  1 in {X:>10,.0f}: {wait(X, False):7.1f}  / {wait(X, True):8.1f}")


if __name__ == "__main__":
    main()
