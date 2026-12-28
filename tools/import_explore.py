#!/usr/bin/env python3
"""Build Data/Explore.lua from Legacy Forever's data (GPL-3.0-or-later).

Reads Data/Legacy.lua (exploration objectives per zone, their overlay keys and map
points, and the area names) and Data/Explore.lua (area outlines, for objectives
that come without a point). Usage:

    python3 tools/import_explore.py ../legacy-forever
"""
import re
import sys
from pathlib import Path


def block(text, start):
    """The text between the brace at start and its match."""
    depth = 0
    for i in range(start, len(text)):
        c = text[i]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:i]
    raise ValueError("unbalanced")


def top_entries(body):
    """[uiMap] = { ... } entries at the top level of a table body."""
    out = {}
    for m in re.finditer(r"\[(\d+)\]\s*=\s*\{", body):
        # Only take entries at depth 0 of this body.
        if body[:m.start()].count("{") != body[:m.start()].count("}"):
            continue
        out[int(m.group(1))] = block(body, m.end() - 1)
    return out


def section(text, name):
    m = re.search(r"\n\t" + name + r" = \{", text)
    return block(text, m.end() - 1)


def inside(px, py, ring):
    hit = False
    n = len(ring)
    for i in range(n):
        x1, y1 = ring[i]
        x2, y2 = ring[(i + 1) % n]
        if (y1 > py) != (y2 > py) and px < (x2 - x1) * (py - y1) / (y2 - y1) + x1:
            hit = not hit
    return hit


MARGIN = 25     # yards from an area's edge that a point should keep
SPARES = 3      # other points to try when the first uncovers nothing
APART = 80      # yards between the points of one area


def spots(rings, w, h, given=None):
    """Points well inside an area's outline, best first. A given point is kept when it
    lies in the outline with room to spare; some published ones do not."""
    def within(x, y):
        return sum(inside(x, y, r) for r in rings) % 2 == 1

    def margin(x, y):
        best = 1e9
        for r in rings:
            for (ax, ay), (bx, by) in zip(r, r[1:] + r[:1]):
                px, py, dx, dy = ax * w, ay * h, (bx - ax) * w, (by - ay) * h
                d = dx * dx + dy * dy
                t = max(0, min(1, ((x * w - px) * dx + (y * h - py) * dy) / d)) if d else 0
                best = min(best, ((px + t * dx - x * w) ** 2 + (py + t * dy - y * h) ** 2) ** 0.5)
        return best

    xs = [p[0] for r in rings for p in r]
    ys = [p[1] for r in rings for p in r]
    grid = []
    n = 40
    for i in range(1, n):
        for j in range(1, n):
            x = min(xs) + (max(xs) - min(xs)) * i / n
            y = min(ys) + (max(ys) - min(ys)) * j / n
            if 0 < x < 1 and 0 < y < 1 and within(x, y):
                grid.append((margin(x, y), x, y))
    if not grid:
        return [given or point_in(rings)]
    deepest = max(grid)
    if given and within(*given) and margin(*given) >= min(MARGIN, deepest[0] / 2):
        out = [given]
    else:
        out = [deepest[1:]]
    grid = [g for g in grid if g[0] >= min(MARGIN, deepest[0] / 2)]
    while len(out) < 1 + SPARES:
        def gap(g):
            return min((((g[1] - x) * w) ** 2 + ((g[2] - y) * h) ** 2) ** 0.5 for x, y in out)
        far = max(grid, key=gap)
        if gap(far) < APART:
            break
        out.append(far[1:])
    return out


def point_in(rings):
    """A point inside the largest outline: its centre if inside, else the vertex
    nearest that centre, nudged toward it."""
    ring = max(rings, key=len)
    cx = sum(p[0] for p in ring) / len(ring)
    cy = sum(p[1] for p in ring) / len(ring)
    if inside(cx, cy, ring):
        return cx, cy
    best = min(ring, key=lambda p: (p[0] - cx) ** 2 + (p[1] - cy) ** 2)
    for t in (0.2, 0.1, 0.05, 0.0):
        x, y = best[0] + (cx - best[0]) * t, best[1] + (cy - best[1]) * t
        if t == 0.0 or inside(x, y, ring):
            return x, y


def main():
    lf = Path(sys.argv[1] if len(sys.argv) > 1 else "../legacy-forever")
    legacy = (lf / "Data/Legacy.lua").read_text(encoding="utf-8")
    explore = (lf / "Data/Explore.lua").read_text(encoding="utf-8")
    build = re.search(r'from WoW: Forever build (\d+(?:\.\d+)*)', legacy).group(1)

    names = {}
    for zone, body in top_entries(section(legacy, "completion")).items():
        for m in re.finditer(r'key = "([\d:]+)",\s*name = "((?:[^"\\]|\\.)*)"', body):
            names[(zone, m.group(1))] = m.group(2)

    outlines, size = {}, {}
    zones_ex = top_entries(block(explore, explore.index("zones = {") + len("zones = ") ))
    for zone, body in zones_ex.items():
        size[zone] = tuple(float(re.search(k + r" = ([\d.]+)", body).group(1)) for k in ("width", "height"))
        for m in re.finditer(r'\["([\d:]+)"\]\s*=\s*\{', body):
            inner = block(body, m.end() - 1)
            rings = []
            for r in re.finditer(r"\{([^{}]*)\}", inner):
                nums = [float(v) for v in re.findall(r"-?[\d.]+", r.group(1))]
                rings.append(list(zip(nums[0::2], nums[1::2])))
            if rings:
                outlines[(zone, m.group(1))] = rings

    zones = {}
    moved = 0
    for zone, body in top_entries(section(legacy, "zones")).items():
        for m in re.finditer(r"\{([^{}]*kind = \"explore\"[^{}]*)\}", body):
            e = m.group(1)
            km = re.search(r'key = "([\d:]+)"', e)
            if not km:
                continue   # no map overlay: the map cannot show whether it is explored
            key = km.group(1)
            ach = int(re.search(r"achievement = (\d+)", e).group(1))
            x = re.search(r"x = ([\d.]+)", e)
            y = re.search(r"y = ([\d.]+)", e)
            given = (float(x.group(1)), float(y.group(1))) if x and y else None
            if (zone, key) in outlines:
                points = spots(outlines[(zone, key)], *size[zone], given)
                moved += points[0] != given
            elif given:
                points = [given]
            else:
                continue
            crit = int(re.search(r"criteria = (\d+)", e).group(1))
            zones.setdefault(zone, []).append((key, points, ach, names.get((zone, key), ""), crit))

    lines = [
        "-- Waystride exploration data, generated by tools/import_explore.py. Do not edit by hand.",
        "-- From Legacy Forever by cjber (https://github.com/cjber/legacy-forever, GPL-3.0-or-later),",
        "-- WoW: Forever build " + build + ". See NOTICE.md.",
        "--",
        "-- zones[uiMap] = { {overlayKey, x, y, achievement, areaName, criteria, {x, y, ...}}, ... }",
        "--   overlayKey: \"offsetX:offsetY:width:height\" of the map overlay the area uncovers.",
        "--   x, y: a point well inside the area's real outline, 0-1 on the zone map.",
        "--   The last list has more such points, for when the first uncovers nothing.",
        "local _, ns = ...",
        "if ns.disabled then return end",
        "",
        "ns.ExploreData = {",
        'build = "' + build + '",',
        "zones = {",
    ]
    total = 0
    for zone in sorted(zones):
        items = ", ".join(
            '{"%s", %.3f, %.3f, %d, "%s", %d, {%s}}' % (
                k, p[0][0], p[0][1], a, n, c, ", ".join("%.3f, %.3f" % q for q in p[1:]))
            for k, p, a, n, c in zones[zone])
        lines.append("  [%d] = { %s }," % (zone, items))
        total += len(zones[zone])
    lines += ["},", "}", ""]
    out = Path(__file__).resolve().parent.parent / "Data/Explore.lua"
    out.write_text("\n".join(lines), encoding="utf-8")
    print("%d zones, %d areas (%d points moved into their outline) -> %s" % (len(zones), total, moved, out))


if __name__ == "__main__":
    main()
