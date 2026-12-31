// App fixtures for the text, type, badge and colour checks: each red trips exactly its rule, and each green is a near miss.
const ICON = '<svg width="12" height="12" aria-hidden="true"><rect width="12" height="12" fill="currentColor"/></svg>';
const sizes = (list, attrs = '') => `<div${attrs}>${list.map((s) => `<p style="font-size: ${s}px">Size ${s}</p>`).join('')}</div>`;
const rows = (cells) => `<ul>${cells.map((c) => `<li>${c}</li>`).join('')}</ul>`;
const BADGE = '.badge { display: inline-block; padding: 0 8px; background: #e3e6ea; border-radius: 4px; } .tint { color: #2f6fb3; }';

export default [
  { rule: 'text.unusual-chars', kind: 'red', name: 'a section sign in a heading', html: '<h2>\u00A7 Scope</h2>' },
  { rule: 'text.unusual-chars', kind: 'red', name: 'a pilcrow in ::before content', css: '.para::before { content: "\u00B6 "; }', html: '<p class="para">Rules</p>' },
  { rule: 'text.unusual-chars', kind: 'green', name: 'the word section, and a sign inside code', html: '<p>Section 3 covers scope</p><p><code>s/\u00A7/x/</code></p>' },
  { rule: 'text.invented-metrics', kind: 'red', name: 'a count with a plus split across elements', html: '<p>Trusted by <strong>10,000+</strong> teams</p>' },
  { rule: 'text.invented-metrics', kind: 'red', name: 'a multiplier boast', html: '<p>Scans run 7x faster</p>' },
  { rule: 'text.invented-metrics', kind: 'green', name: 'real counts and a sum in code', html: '<p>3 scans ran in 12 s</p><p><code>1+1</code></p>' },
  { rule: 'text.eyebrow', kind: 'red', name: 'a small label above the h1', html: '<p style="font-size: 12px; margin: 0">Overview</p><h1 style="margin: 0">Projects</h1>' },
  { rule: 'text.eyebrow', kind: 'red', name: 'a tracked label at nearly the heading size', html: '<p style="font-size: 24px; letter-spacing: 0.1em; margin: 0">Overview</p><h1 style="margin: 0">Projects</h1>' },
  { rule: 'text.eyebrow', kind: 'green', name: 'a breadcrumb link above the h1', html: '<nav aria-label="Breadcrumb"><a href="#projects" style="font-size: 12px">Projects</a></nav><h1 style="margin: 0">Scope</h1>' },
  { rule: 'text.eyebrow', kind: 'green', name: 'a line of text at 0.8 of the heading size', html: '<p style="font-size: 24px; margin: 0">Projects</p><h1 style="margin: 0">Scope</h1>' },
  { rule: 'text.input-one-label', kind: 'red', name: 'a hint under an input', html: '<label for="n">Name</label><input id="n" aria-describedby="h"><p id="h">Use your full name</p>' },
  { rule: 'text.input-one-label', kind: 'red', name: 'an aria-description', html: '<label for="n">Name</label><input id="n" aria-description="Use your full name">' },
  { rule: 'text.input-one-label', kind: 'green', name: 'an error linked while invalid', html: '<label for="n">Name</label><input id="n" aria-invalid="true" aria-describedby="e"><p id="e">Name is required</p>' },
  { rule: 'text.input-one-label', kind: 'green', name: 'an alert linked to a valid input', html: '<label for="n">Name</label><input id="n" aria-describedby="e"><p id="e" role="alert">Saved</p>' },
  { rule: 'type.font-sizes', kind: 'red', name: '6 font sizes in a view', html: sizes([11, 13, 17, 19, 21, 23]) },
  { rule: 'type.font-sizes', kind: 'red', name: '4 font sizes in 1 component', html: sizes([12, 14, 16, 18], ' data-source="Card.tsx:3"') },
  { rule: 'type.font-sizes', kind: 'green', name: '3 sizes in a component and 5 in the view', html: sizes([12, 14, 16], ' data-source="Card.tsx:3"') + sizes([18, 20], ' data-source="Rail.tsx:9"') },
  { rule: 'less.badge-exception', kind: 'red', name: 'a filled badge', css: BADGE, html: '<p>Scan <span class="badge">Failed</span></p>' },
  { rule: 'less.badge-exception', kind: 'red', name: 'a tinted mark on every row', css: BADGE, html: rows(['Scan 1', 'Scan 2', 'Scan 3'].map((s) => `${s} <span class="tint">${ICON} Stale</span>`)) },
  { rule: 'less.badge-exception', kind: 'green', name: 'a tinted mark on 1 row of 3', css: BADGE, html: rows([`Scan 1 <span class="tint">${ICON} Stale</span>`, 'Scan 2', 'Scan 3']) },
  { rule: 'colour.text-and-icons', kind: 'red', name: 'a chromatic fill on a card', html: '<div class="card" style="background: #2f6fb3; color: #ffffff">Plan</div>' },
  { rule: 'colour.text-and-icons', kind: 'red', name: 'a coloured heading', html: '<h2 style="color: #2f6fb3">Findings</h2>' },
  { rule: 'colour.text-and-icons', kind: 'red', name: 'a coloured number', html: '<p>Open <span style="color: #2f6fb3">12</span></p>' },
  { rule: 'colour.text-and-icons', kind: 'red', name: 'coloured prose', html: '<p style="color: #2f6fb3">The agent found 3 hosts that answer on the scanned port today</p>' },
  { rule: 'colour.text-and-icons', kind: 'red', name: '3 hues in 1 row', html: rows(['<span style="color: #2f6fb3">agent</span> <span style="color: #8a4600">task</span> <span style="color: #1f6e30">host</span>']) },
  { rule: 'colour.text-and-icons', kind: 'green', name: 'a kind tinted in prose and 2 hues in a row', html: `<p>Agent <span style="color: #2f6fb3">scanner</span> found 3 hosts</p>${rows(['<span style="color: #2f6fb3">agent</span> <span style="color: #8a4600">task</span>'])}` },
  { rule: 'colour.text-and-icons', kind: 'green', name: 'a faint tint behind a selected row', html: '<div style="background: rgb(47 111 179 / 0.08)">Selected scope</div>' },
];
