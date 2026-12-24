# Rebuilds Data/TravelData.lua from a Leveling Advisor checkout (GPL-3.0).
# Usage: python3 tools/import_travel.py ../leveling-advisor/LevelingAdvisor/Data Data/TravelData.lua
import re, sys

src, dst = sys.argv[1], sys.argv[2]

def braced(s, i):
    # s[i] == '{'; return index just past the matching '}'
    depth = 0
    for j in range(i, len(s)):
        if s[j] == '{': depth += 1
        elif s[j] == '}':
            depth -= 1
            if depth == 0: return j + 1
    raise ValueError("unbalanced")

z = open(src + '/Zones.lua').read()
zones = []
for m in re.finditer(r'^  \[(\d+)\] = \{name = "((?:[^"\\]|\\.)*)", continent = (\d+)', z, re.M):
    mid, name, cont = m.groups()
    end = braced(z, m.start() + z[m.start():].index('{'))
    row = z[m.start():end]
    land = re.search(r'landmass = (\d+)', row)
    li = row.index('links = {') + len('links = ')
    links_txt = row[li:braced(row, li)]
    ls = []
    for l in re.finditer(r'\{to = (\d+), kind = "(\w+)", x = ([\d.]+), y = ([\d.]+), label = "(?:[^"\\]|\\.)*"(?:, faction = (\d+))?\}', links_txt):
        to, kind, x, y, f = l.groups()
        if kind in ("boat", "zeppelin", "tram", "portal"):
            ls.append('{%s, "%s", %s, %s, %s}' % (to, kind, x, y, f or 'nil'))
    minl = re.search(r'minLevel = (\d+)', row); maxl = re.search(r'maxLevel = (\d+)', row)
    zones.append('  [%s] = { "%s", %s, %s, { %s }, %s, %s },' % (mid, name, cont, land.group(1) if land else cont, ', '.join(ls),
                 minl.group(1) if minl else 'nil', maxl.group(1) if maxl else 'nil'))

p = open(src + '/Passes.lua').read()
cut = p.index('walks') if 'walks = {' in p else len(p)
rows = re.findall(r'\{(\d+), (\d+), ([\d.-]+), ([\d.-]+), (\d+), (-?\d+), (-?\d+)(?:, (\d+))?\}', p[:p.index('walks = {')] if 'walks = {' in p else p)
cr = ['{%s,%s,%s,%s,%s}' % (r[0], r[1], r[2], r[3], r[7] if r[7] else 3) for r in rows]

header = '''-- Waystride travel data.
--
-- Zones, level ranges, dungeons, class trainers and the rides (boats, zeppelins,
-- trams, portals) come from Leveling Advisor
-- (https://github.com/nkorent/leveling-advisor, GPL-3.0), which took the rides from
-- OpenMap (https://github.com/openmap-world/openmap, MIT).
-- Zone border crossings come from Leveling Advisor's Data/Passes.lua, derived from the
-- walking maps of Shortest Path Forever by Cillian Berragan
-- (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later).
-- See NOTICE.md. Regenerate with tools/import_travel.py; do not edit by hand.
--
-- zones[uiMap] = { name, continent, landmass, { {toUiMap, kind, x, y, faction}, ... }, minLevel, maxLevel }
--   faction: 1 Alliance, 2 Horde, nil both. x, y: the departure on this zone's map.
-- crossings = { {fromUiMap, toUiMap, x, y, flags}, ... }; x, y on the from map.
--   flags: 1 you can walk to it from the from zone, 2 you can walk on into the to zone, 3 both.

local _, ns = ...
if ns.disabled then return end

ns.TravelData = {
zones = {
'''
# Dungeons: name, entrance, level range, group size, quests, typical run seconds.
d = open(src + '/Dungeons.lua').read()
dungeons = []
for m in re.finditer(r'^  (\w+) = \{name = "((?:[^"\\]|\\.)*)", entrance = \{(\d+), ([\d.]+), ([\d.]+)\}, minLevel = (\d+), maxLevel = (\d+), groupSize = (\d+), faction = (\d+), live = (\w+), quests = \{([^}]*)\}(?:, run = (\d+))?', d, re.M):
    key, name, emap, ex, ey, mn, mx, gs, fac, live, qs, run = m.groups()
    if live != 'true': continue
    dungeons.append('  %s = { "%s", %s, %s, %s, %s, %s, %s, %s, { %s }, %s },' % (key, name, emap, ex, ey, mn, mx, gs, fac, qs.strip(), run or 'nil'))
t = open(src + '/Trainers.lua').read()
trainers = re.findall(r'^  (\w+) = ("[^"]*"),', t, re.M)

body = ('\n'.join(zones) + '\n},\ncrossings = {\n' + ',\n'.join(','.join(cr[i:i+6]) for i in range(0, len(cr), 6))
        + '\n},\n-- dungeons[key] = { name, entranceUiMap, x, y, minLevel, maxLevel, groupSize, faction, {questIds}, runSeconds }\ndungeons = {\n'
        + '\n'.join(dungeons)
        + '\n},\n-- trainers[CLASS] = "npcId\\tfaction\\tuiMap\\tx\\ty\\tname\\n..." (faction 1 Alliance, 2 Horde, 3 both)\ntrainers = {\n'
        + '\n'.join('  %s = %s,' % (k, v) for k, v in trainers)
        + '\n},\n}\n')
open(dst, 'w').write(header + body)
print(len(zones), 'zones', len(cr), 'crossings', len(dungeons), 'dungeons', len(trainers), 'trainer classes')
