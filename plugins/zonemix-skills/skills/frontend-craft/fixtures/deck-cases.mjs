// Deck fixtures: each red trips exactly its rule, and each green is a near miss that must pass.
const NAMES = ['Harness', 'Collector', 'Datastore', 'Viewer', 'Tracer', 'Importer', 'Ledger', 'Report'];
// 8 nodes in 2 rows of 4 across a 1760 px wide svg of the given height.
const graph = (height) => `<svg class="main" viewBox="0 0 1760 ${height}" style="height: ${height}px" role="img" aria-label="8 systems">${NAMES.map((name, i) => {
  const x = (i % 4) * 520;
  const y = i < 4 ? 0 : height - 120;
  const edge = i % 4 < 3 ? `<path class="edge" d="M${x + 200} ${y + 60} H${x + 520}"/>` : '';
  return `<rect class="node${i === 2 ? ' accent' : ''}" x="${x}" y="${y}" width="200" height="120" rx="12"/><text x="${x + 100}" y="${y + 72}" text-anchor="middle" font-size="32">${name}</text>${edge}`;
}).join('')}<path class="edge" d="M1140 120 V${height - 120}"/></svg>`;
const GRAPH = graph(820);
const PARAGRAPHS = '<p>The harness sends counts to the collector. The collector keeps them for 1 hour.</p><p>The datastore holds every count. Viewer reads it.</p><p>Tracer reads the same store. The team sees 1 timeline.</p>';

const TWO = [{}, { title: 'Viewer reads the datastore', a: 'Datastore', b: 'Viewer', note: 'Viewer reads the same datastore, so the team sees 1 timeline.' }];

export default [
  { rule: 'deck.*', kind: 'green', name: 'two slides that pass every deck check', slides: TWO, opts: { terms: ['Collector', 'Datastore', 'Viewer'] } },
  { rule: 'deck.canvas', kind: 'red', name: 'slide box is 1600 by 900', css: '.slide { width: 1600px; height: 900px; } svg.main { width: 1440px; height: 700px; }' },
  { rule: 'deck.canvas', kind: 'green', name: 'a canvas scaled down by a transform keeps its 1920 by 1080 box', css: '.slide.on { transform: scale(0.5); transform-origin: 0 0; }' },
  { rule: 'deck.headline', kind: 'red', name: 'headline at 60 px', css: 'h1 { font-size: 60px; }' },
  { rule: 'deck.headline', kind: 'red', name: 'no headline', slides: [{ title: '' }], css: 'h1 { display: none; }' },
  { rule: 'deck.headline', kind: 'green', name: 'headline at exactly 76 px', css: 'h1 { font-size: 76px; }' },
  { rule: 'deck.visual', kind: 'red', name: 'diagram covers a third of the slide', css: 'svg.main { height: 400px; }' },
  { rule: 'deck.visual', kind: 'red', name: 'a short card stretched tall with empty padding', slides: [{ visual: '<div data-visual class="panel"><p>Collector</p><p>Datastore</p></div>' }], css: '.panel { box-sizing: border-box; width: 1760px; height: 860px; margin-top: 40px; padding: 40px; background: #2a2d33; font-size: 40px; }' },
  { rule: 'deck.visual', kind: 'red', name: 'a full-size svg with a small drawing and a background rect', slides: [{ visual: '<svg class="main" viewBox="0 0 1760 820" role="img" aria-label="Collector"><rect width="1760" height="820" fill="#22252a"/><rect class="node" x="0" y="0" width="420" height="160" rx="12"/><text x="210" y="95" text-anchor="middle">Collector</text></svg>' }] },
  { rule: 'deck.visual', kind: 'green', name: 'a full-width graph of 8 nodes spread across the slide', slides: [{ visual: GRAPH }] },
  { rule: 'deck.visual', kind: 'green', name: 'a full-width graph of 8 nodes at a 3 to 1 aspect ratio', slides: [{ visual: graph(587) }] },
  { rule: 'deck.visual', kind: 'green', name: 'an HTML grid of cards whose text spans the slide', slides: [{ visual: '<div data-visual class="grid"><p>Collector</p><p>Datastore</p><p>Viewer</p><p>Tracer</p></div>' }], css: '.grid { display: grid; grid-template-columns: 1fr 1fr; align-content: space-between; height: 860px; margin-top: 40px; font-size: 40px; } .grid p { margin: 0; } .grid p:nth-child(even) { text-align: right; }' },
  { rule: 'deck.visual', kind: 'green', name: 'a title slide has no visual', slides: [{ attrs: ' data-kind="title"', svg: '' }], css: 'svg.main { height: 400px; }' },
  { rule: 'deck.caption', kind: 'red', name: 'a caption sentence under the diagram', slides: [{ extra: '\n  <p class="label">The collector sends its counts every hour.</p>' }] },
  { rule: 'deck.caption', kind: 'green', name: 'a short label under the diagram', slides: [{ extra: '\n  <p class="label">Hourly counts</p>' }] },
  { rule: 'deck.big-number', kind: 'red', name: 'a big-number tile', slides: [{ extra: '\n  <p class="label big">99%</p>' }], css: '.big { font-size: 120px; }' },
  { rule: 'deck.big-number', kind: 'green', name: 'a number inside a small label', slides: [{ extra: '\n  <p class="label">2 gaps</p>' }] },
  { rule: 'deck.title-colour', kind: 'red', name: 'a highlighted phrase in the title', slides: [{ title: 'Telemetry reaches <span class="hl">the datastore</span>' }], css: '.hl { color: #4a90d9; }' },
  { rule: 'deck.title-colour', kind: 'red', name: 'titles differ in colour across slides', slides: TWO, css: '.slide + .slide h1 { color: #c8ccd2; }' },
  { rule: 'deck.one-accent', kind: 'red', name: 'a second accent colour', css: '.node:not(.accent) { stroke: #d9534f; stroke-width: 4; }' },
  { rule: 'deck.one-accent', kind: 'green', name: 'the 1 accent at 2 opacities', css: '.node:not(.accent) { stroke: rgb(74 144 217 / 0.4); }' },
  { rule: 'deck.shadow', kind: 'red', name: 'a neutral shadow under the diagram', css: 'svg.main { box-shadow: 0 8px 24px rgb(0 0 0 / 0.4); }' },
  { rule: 'deck.warning-icon', kind: 'red', name: 'a warning triangle marks a gap', slides: [{ extra: '\n  <p class="label">\u26A0 Gap</p>' }] },
  { rule: 'deck.warning-icon', kind: 'green', name: 'a word marks the gap', slides: [{ extra: '\n  <p class="label">Gap</p>' }] },
  { rule: 'deck.edge-words', kind: 'red', name: 'a label on the edge', slides: [{ svg: '\n    <text x="880" y="420" text-anchor="middle">hourly</text>' }] },
  { rule: 'deck.edge-words', kind: 'green', name: 'a label in empty space away from the edge', slides: [{ svg: '\n    <text x="200" y="600" text-anchor="middle">Hourly</text>' }] },
  { rule: 'deck.notes', kind: 'red', name: 'a slide with no speaker note', slides: [{ note: null }] },
  { rule: 'deck.notes', kind: 'red', name: 'a speaker note with an em dash', slides: [{ note: 'The collector sends its counts \u2014 once an hour.' }] },
  { rule: 'deck.notes', kind: 'green', name: 'a note of 6 sentences in 3 short paragraphs', slides: [{ note: PARAGRAPHS }] },
  { rule: 'deck.notes', kind: 'green', name: 'NOTES paragraphs split by blank lines', slides: [{ note: null }], script: 'const NOTES = { 1: "The harness sends counts to the collector. The collector keeps them for 1 hour.\\n\\nThe datastore holds every count. Viewer reads it.\\n\\nTracer reads the same store. The team sees 1 timeline." };' },
  { rule: 'deck.notes', kind: 'green', name: 'a note kept in the NOTES object', slides: [{ note: null }], script: 'const NOTES = { 1: "The collector sends its counts to the datastore once an hour." };' },
  { rule: 'deck.terms', kind: 'red', name: 'a system on the term list is missing', opts: { terms: ['Collector', 'Tracer'] } },
];
