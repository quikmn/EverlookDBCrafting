"""Write EverlookDBCrafting/CastTimes.lua: each recipe spell's cast time from the WoW Forever client tables."""
import csv, os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
T = sys.argv[1] if len(sys.argv) > 1 else r'D:\Dev\ForeverMiner\out\tables'
data = open(os.path.join(ROOT, 'Data.lua'), encoding='utf-8').read()
i = data.index('items = {')
spells = {int(m) for m in re.findall(r'^\{(\d+),"', data[:i], re.M)}
times = {}
with open(T + r'\SpellCastTimes.csv', encoding='utf-8') as f:
    for r in csv.DictReader(f):
        times[int(r['ID'])] = int(r['Base'])
cast = {}
with open(T + r'\SpellMisc.csv', encoding='utf-8') as f:
    for r in csv.DictReader(f):
        s = int(r['SpellID'])
        if s in spells and int(r['DifficultyID']) == 0:
            ms = times.get(int(r['CastingTimeIndex']), 0)
            if ms > 0:
                cast[s] = ms
# in seconds, tenths kept; the most common value is the default
from collections import Counter
secs = {s: round(ms / 1000, 1) for s, ms in cast.items()}
common = Counter(secs.values()).most_common(1)[0][0]
out = ['-- Generated from the WoW Forever client tables (SpellMisc.CastingTimeIndex -> SpellCastTimes.Base, read with',
       '-- ForeverMiner; tools/cast_times.py). Do not edit by hand. Each recipe spell\'s cast time in seconds; the ones not listed take DEFAULT.',
       '-- The client\'s base time: casts in game can be shorter (the guide measures your own casts and prefers those).',
       'local _, ns = ...',
       'ns.CAST = { DEFAULT = %s, by = {' % (repr(common) if common != int(common) else int(common))]
line = ''
for s in sorted(secs):
    if secs[s] == common:
        continue
    v = secs[s]
    item = '[%d]=%s,' % (s, int(v) if v == int(v) else v)
    if len(line) + len(item) > 116:
        out.append('  ' + line); line = ''
    line += item
if line:
    out.append('  ' + line)
out.append('} }')
open(os.path.join(ROOT, 'CastTimes.lua'), 'w', encoding='utf-8', newline='\n').write('\n'.join(out) + '\n')
print(len(spells), len(cast), common, Counter(secs.values()).most_common(6))

