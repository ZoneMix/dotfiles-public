// Builds each fixture case into a whole HTML page. A case changes 1 thing in a page that passes every check.
const APP_CSS = `
body { margin: 0; padding: 24px; background: #f6f7f9; color: #1d2026; font: 15px/1.5 Inter, system-ui, sans-serif; }
main { display: grid; gap: 16px; }
code, samp, kbd, pre { font-family: ui-monospace, Menlo, monospace; }
.card { padding: 16px; background: #ffffff; border: 1px solid #d5d9e0; border-radius: 8px; }
button, input, select { box-sizing: border-box; height: 40px; padding: 8px 16px; font: inherit; color: #1d2026; background: #ffffff; border: 1px solid #a9b0bb; border-radius: 6px; }
a { color: #1d2026; }
.primary { color: #ffffff; background: #2f6fb3; border-color: #2f6fb3; }
`;

const DECK_CSS = `
body { margin: 0; background: #1b1d21; color: #e8e8e8; font-family: Inter, system-ui, sans-serif; }
.slide { display: none; position: relative; width: 1920px; height: 1080px; box-sizing: border-box; padding: 80px; background: #1b1d21; }
.slide.on { display: block; }
h1 { margin: 0; font-size: 80px; font-weight: 600; color: #e8e8e8; }
svg.main { display: block; width: 1760px; height: 820px; margin-top: 40px; }
svg.main text { fill: #e8e8e8; font-size: 40px; }
.node { fill: #2a2d33; stroke: #6b6f76; stroke-width: 2; }
.node.accent { stroke: #4a90d9; stroke-width: 4; }
.edge { fill: none; stroke: #6b6f76; stroke-width: 3; }
aside.notes { display: none; }
.label { position: absolute; left: 80px; bottom: 60px; font-size: 32px; }
`;

const SHOW = `
const slides = [...document.querySelectorAll('section.slide')];
const show = () => {
  const n = Math.min(Math.max(parseInt(location.hash.slice(1), 10) || 1, 1), slides.length);
  slides.forEach((s, i) => s.classList.toggle('on', i === n - 1));
};
addEventListener('hashchange', show);
show();
`;

const page = (title, css, body, script = '', head = '') => `<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>${title}</title><style>${css}</style>${head}</head>
<body>
${body}
${script ? `<script>${script}</script>` : ''}
</body>
</html>
`;

export const appPage = (c) => page(`${c.rule} ${c.kind}`, APP_CSS + (c.css || ''), `<main>\n${c.html}\n</main>`, c.script);

// A driver case's page: its script sees API, the folder its api files are served from.
export const drivePage = (c, api) => page(`${c.rule} ${c.kind}`, `${APP_CSS}#list p { margin: 0; }${c.css || ''}`, `<main>\n${c.html}\n</main>`,
  `const API = ${JSON.stringify(api)};\n${c.script || ''}`, c.head);

// A slide that passes every deck check. Each slot replaces 1 part of it.
export function slide({ title = 'Telemetry reaches the datastore', a = 'Collector', b = 'Datastore', svg = '', visual = null, extra = '', note = 'The collector sends its counts to the datastore once an hour.', attrs = '' } = {}) {
  const diagram = `<svg class="main" viewBox="0 0 1760 820" role="img" aria-label="${a} to ${b}">
    <rect class="node" x="0" y="0" width="420" height="160" rx="12"/>
    <text x="210" y="95" text-anchor="middle">${a}</text>
    <path class="edge" d="M420 80 C 880 80, 880 740, 1340 740"/>
    <rect class="node accent" x="1340" y="660" width="420" height="160" rx="12"/>
    <text x="1550" y="755" text-anchor="middle">${b}</text>${svg}
  </svg>`;
  return `<section class="slide"${attrs}>
  <h1>${title}</h1>
  ${visual ?? diagram}${extra}${note === null ? '' : `\n  <aside class="notes">${note}</aside>`}
</section>`;
}

export const deckPage = (c) => page(`${c.rule} ${c.kind}`, DECK_CSS + (c.css || ''), (c.slides || [{}]).map(slide).join('\n'), (c.script || '') + SHOW);
