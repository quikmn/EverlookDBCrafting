// The site's own route for a few professions, for the parity test (tests/run.py): everlookdb.com's route rule
// (web/profguide.js, imported) run on web/data/guides.json. Prices are the site's effort weights (source(id).e), through the
// site's gold-route path (a price function, a score of the material cost, the tier factors of web/learntier.js).
//   node tests/parity.mjs <Quarry dir> <side a|h> <skill>[@from-to] [...]  ->  JSON { "skill[@from-to]": [[from, to, spell, n], ...] }
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const [quarry, side, ...skills] = process.argv.slice(2);
const { useData, indexMakers, prepare, source, mainPool, analyse } = await import(pathToFileURL(join(quarry, 'web/profguide.js')).href);
const G = JSON.parse(readFileSync(join(quarry, 'web/data/guides.json'), 'utf8'));
useData(G);
indexMakers();
const base = (id) => { const e = source(id).e; return { e, gold: e }; };
const out = {};
for (const id of skills) {
  // "197@105-230": that part of the route only
  const [prof, range] = id.split('@');
  const [from, cap] = range ? range.split('-').map(Number) : [1, 300];
  const p = prepare(G.professions.find((x) => String(x.id) === prof), side);
  const m = analyse(mainPool(p.recipes, side), base, (r, c) => c.e, side, null, null, { from, cap });
  out[id] = m.guide.steps.map((st) => [st.from, st.to, st.r.spell, st.n]);
  out[id + ':stall'] = m.guide.stall ?? null;
}
process.stdout.write(JSON.stringify(out));
