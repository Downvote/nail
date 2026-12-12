"""When a hammer first finds a material rarer than itself.

For hammers of 1 in X, the chance that a material rarer than X has come up
by a given slab, and the slab it comes up on, on average: from the luck
formula in Shared.Logic.Run (luckAt, rollAt) and its constants in
Shared.Config, with the pity (LUCK_PITY_AT) and without. Used to tune
LUCK_GUARANTEE_AT, LUCK_RAMP_EXP and LUCK_PITY_AT.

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
    k = {n: constant(src, n) for n in ("LUCK_PER_BREAK", "LUCK_GUARANTEE_AT", "LUCK_RAMP_EXP", "LUCK_PITY_AT",
                                       "HAMMER_LUCK_EXP")}
    spec = src[src.index("local MATERIAL_SPECS"):]
    chances = sorted(float(c.replace("_", "")) for c in re.findall(r'm\(\s*"\w+",\s*"[^"]*",\s*([0-9_.e]+),', spec))

    def rarer(X: float) -> float | None:
        return next((c for c in chances if c > X), None)

    def luck(X: float, n: int) -> float:
        stat = X ** k["HAMMER_LUCK_EXP"]
        climb = 1 + k["LUCK_PER_BREAK"] * stat * n
        R = rarer(X) if X > 1 else None
        if R:
            at = k["LUCK_GUARANTEE_AT"]
            ramp = R * (min(n, at) / at) ** k["LUCK_RAMP_EXP"]
            if n > at:
                ramp += k["LUCK_PER_BREAK"] * stat * (n - at)
            climb = max(climb, ramp)
        return max(climb, 1 + k["LUCK_PER_BREAK"] * n)

    pity = int(k["LUCK_PITY_AT"])
    print(f"{'hammer':>14}  {'rarer':>11}  by slab 10   20   25   29 | mean slab, no pity / pity at {pity}")
    for target in (10, 100, 1_000, 10_000, 100_000, 1_000_000):
        X = min(chances, key=lambda c: abs(math.log(c / target)))
        R = rarer(X)
        if not R:
            continue
        miss, by, mean_pity = 1.0, {}, 0.0
        mean_free, miss_free = 0.0, 1.0
        for slab in range(1, 400):
            p = min(1.0, luck(X, slab - 1) / R)
            mean_free += slab * miss_free * p
            miss_free *= 1 - p
            q = 1.0 if slab == pity else p
            if slab <= pity:
                mean_pity += slab * miss * q
                miss *= 1 - q
            by[slab] = 1 - miss_free
        print(f"{'1 in ' + format(X, ',.0f'):>14}  {format(R, ',.0f'):>11}  "
              + "  ".join(f"{by[s]:5.0%}" for s in (10, 20, 25, 29)) + f" | {mean_free:5.1f} / {mean_pity:5.1f}")


if __name__ == "__main__":
    main()
