// Driver fixtures: pages the audit driver loads with held API responses, hovers, selects and reloads.
// Each page's script sees API, the folder its api files are served from. Each red trips exactly its rule.
const ITEMS = { 'items.json': ['Scope', 'Hosts', 'Findings'] };
const LOAD = "fetch(API + 'items.json').then((r) => r.json())";
const render = (target) => `.then((items) => { document.getElementById('${target}').innerHTML = items.map((i) => '<p>' + i + '</p>').join(''); })`;
const TABS = '<div role="tablist"><button role="tab" aria-selected="true">Open</button><button role="tab" aria-selected="false">Closed</button></div>';
const SELECT_TAB = `const tabs = [...document.querySelectorAll('[role=tab]')];
const choose = (t) => tabs.forEach((x) => x.setAttribute('aria-selected', String(x === t)));`;
const URL_TABS = `${SELECT_TAB}
const named = (n) => tabs.find((t) => t.textContent === n);
if (named(new URLSearchParams(location.search).get('tab'))) choose(named(new URLSearchParams(location.search).get('tab')));
tabs.forEach((t) => t.addEventListener('click', () => { choose(t); history.replaceState(null, '', '?tab=' + t.textContent); }));`;
const HASH_TABS = `${SELECT_TAB}
const named = (n) => tabs.find((t) => t.textContent === n);
const routed = () => new URLSearchParams(location.hash.split('?')[1] ?? '').get('tab');
if (named(routed())) choose(named(routed()));
tabs.forEach((t) => t.addEventListener('click', () => { choose(t); location.hash = '#/findings?tab=' + t.textContent; }));`;
const FILTER = '<div role="search"><select aria-label="State"><option>Open</option><option>Closed</option></select></div>';
const BUSY = 'const until = performance.now() + 160; while (performance.now() < until) { /* a slow handler */ }';

export default [
  { rule: 'drive.*', kind: 'green', name: 'a page that holds its space, keeps state in the URL and answers fast', api: ITEMS,
    html: `${TABS}<div id="list" style="min-height: 90px"><div data-skeleton style="height: 90px"></div></div><button>Create project</button>`,
    script: `${URL_TABS}\n${LOAD}${render('list')};` },
  { rule: 'layout.no-shift', kind: 'red', name: 'loaded rows push the button down', api: ITEMS,
    html: '<div id="list"></div><button>Create project</button>', script: `${LOAD}${render('list')};` },
  { rule: 'layout.no-shift', kind: 'red', name: 'a late 8 px block pushes the button, a score under 0.0001', html: '<div id="gap"></div><button>Create project</button>',
    script: "setTimeout(() => { document.getElementById('gap').style.height = '8px'; }, 300);" },
  { rule: 'layout.no-shift', kind: 'green', name: 'a late 0.4 px nudge, which Chrome does not report', html: '<div id="gap"></div><button>Create project</button>',
    script: "setTimeout(() => { document.getElementById('gap').style.height = '0.4px'; }, 300);" },
  { rule: 'layout.no-shift', kind: 'red', name: 'a hovered button grows and moves its sibling', css: '.grow:hover { padding: 8px 32px; }',
    html: '<div style="display: flex; gap: 8px"><button class="grow">Save changes</button><button>Discard draft</button></div>' },
  { rule: 'layout.no-shift', kind: 'red', name: 'the selected tab grows taller', css: '[role=tab][aria-selected=true] { height: 44px; }',
    html: TABS, script: `${URL_TABS}` },
  { rule: 'layout.no-shift', kind: 'green', name: 'hover and selection change colour only', css: '.grow:hover { background: #eef1f5; } [role=tab][aria-selected=true] { box-shadow: inset 0 -3px 0 #1d2026; }',
    html: `<div style="display: flex; gap: 8px"><button class="grow">Save changes</button><button>Discard draft</button></div>${TABS}`, script: URL_TABS },
  { rule: 'behavior.one-skeleton', kind: 'red', name: 'a second skeleton replaces the first', api: ITEMS,
    html: '<div id="list" style="height: 90px"><div data-skeleton style="height: 90px"></div></div>',
    script: `${LOAD}.then(() => { document.getElementById('list').innerHTML = '<div data-skeleton style="height: 90px"></div>'; return ${LOAD}; })${render('list')};` },
  { rule: 'behavior.one-skeleton', kind: 'red', name: 'an empty state shows before the data', api: ITEMS,
    html: '<div id="list" style="height: 90px"><p data-empty>No findings yet</p></div>', script: `${LOAD}${render('list')};` },
  { rule: 'behavior.one-skeleton', kind: 'green', name: 'an empty result shows the empty state after loading', api: { 'items.json': [] },
    html: '<div id="list" style="height: 90px"><div data-skeleton style="height: 90px"></div></div>',
    script: `${LOAD}.then((items) => { document.getElementById('list').innerHTML = items.length ? '' : '<p data-empty>No findings yet</p>'; });` },
  { rule: 'behavior.one-skeleton', kind: 'green', name: 'a button that saves after the list has loaded', api: ITEMS,
    css: '@keyframes turn { to { transform: rotate(1turn); } } .turn { display: inline-block; width: 12px; height: 12px; visibility: hidden; } [aria-busy=true] .turn { visibility: visible; animation: turn 1s linear infinite; }',
    html: '<div id="list" style="height: 90px"><div data-skeleton style="height: 90px"></div></div><button id="save"><span class="turn"></span> Save changes</button>',
    script: `${LOAD}${render('list')}.then(() => { document.getElementById('save').setAttribute('aria-busy', 'true'); });` },
  { rule: 'behavior.url-state', kind: 'red', name: 'a tab kept in page state', html: TABS, script: `${SELECT_TAB}\ntabs.forEach((t) => t.addEventListener('click', () => choose(t)));` },
  { rule: 'behavior.url-state', kind: 'red', name: 'a filter kept in page state', html: FILTER },
  { rule: 'behavior.url-state', kind: 'red', name: 'a tab written to the URL but not read back', html: TABS,
    script: `${SELECT_TAB}\ntabs.forEach((t) => t.addEventListener('click', () => { choose(t); history.replaceState(null, '', '?tab=' + t.textContent); }));` },
  { rule: 'behavior.url-state', kind: 'green', name: 'a filter kept in the URL', html: FILTER,
    script: "const s = document.querySelector('select'); const q = new URLSearchParams(location.search).get('state'); if (q) s.value = q;\ns.addEventListener('change', () => history.replaceState(null, '', '?state=' + s.value));" },
  { rule: 'speed.budgets', kind: 'red', name: 'the main content paints after 1.5 s', html: '<div id="late"></div>',
    script: "setTimeout(() => { document.getElementById('late').innerHTML = '<h1>Projects</h1><p>The agent found 3 hosts that answer on the scanned port.</p>'; }, 1500);" },
  { rule: 'speed.budgets', kind: 'red', name: '320 KB of script', html: '<p>Projects</p>', head: '<script src="big.js"></script>', files: { 'big.js': `/*${'x'.repeat(320 * 1024)}*/` } },
  { rule: 'speed.budgets', kind: 'red', name: 'a tab that blocks for 160 ms', html: TABS, script: `${URL_TABS}\ntabs.forEach((t) => t.addEventListener('click', () => { ${BUSY} }));` },
  { rule: 'speed.budgets', kind: 'green', name: '20 hovers that change colour, with a no-op handler', css: '#bar button:hover { background: #eef1f5; }',
    html: `<nav id="bar" style="display: flex; flex-wrap: wrap; gap: 8px">${Array.from({ length: 20 }, (_, i) => `<button>Project ${i + 1}</button>`).join('')}</nav>`,
    script: "document.getElementById('bar').addEventListener('pointerover', () => {});" },
  { rule: 'drive.*', kind: 'green', name: 'a hash-routed app that keeps its tab in the route', api: ITEMS, hash: '#/findings',
    html: `${TABS}<div id="list" style="min-height: 90px"><div data-skeleton style="height: 90px"></div></div><button>Create project</button>`,
    script: `${HASH_TABS}\n${LOAD}${render('list')};` },
  { rule: 'behavior.url-state', kind: 'red', name: 'a hash-routed tab written to the route but not read back', html: TABS, hash: '#/findings',
    script: `${SELECT_TAB}\ntabs.forEach((t) => t.addEventListener('click', () => { choose(t); location.hash = '#/findings?tab=' + t.textContent; }));` },
  { rule: 'speed.budgets', kind: 'green', name: '200 KB of script and a fast tab', html: TABS, head: '<script src="mid.js"></script>', files: { 'mid.js': `/*${'x'.repeat(200 * 1024)}*/` }, script: URL_TABS },
];
