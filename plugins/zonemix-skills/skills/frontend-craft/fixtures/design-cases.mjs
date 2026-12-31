// Design fixtures for design.diversity: pairs of whole pages that share 1 structure (red) or differ in 1 axis (green).
// A red with a fix of its own is a design whose detail placement could not be measured, so it is compared with nothing.
const CSS = `body { margin: 0; font: 15px/1.5 Inter, system-ui, sans-serif; } nav { position: fixed; top: 0; left: 0; height: 100vh; }
main { padding: 24px; } ul { margin: 0; padding: 0; list-style: none; } li { padding: 8px 0; }
aside { position: fixed; top: 0; right: 0; width: 420px; height: 100vh; } [hidden] { display: none; }`;
const ROWS = '<ul><li><a href="#scope">Scope</a></li><li><a href="#hosts">Hosts</a></li><li><a href="#findings">Findings</a></li></ul>';
const LANDING = '<p>Pick a project to start.</p>';
const OPEN = {
  side: '<aside id="detail" hidden><h2>Scope</h2></aside>',
  overlay: '<dialog id="detail"><h2>Scope</h2></dialog>',
  nothing: '',
};
const SHOW = {
  side: "document.getElementById('detail').hidden = false;",
  overlay: "document.getElementById('detail').showModal();",
  nothing: '',
};

const design = ({ nav, detail, list = true }) => `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>design</title><style>${CSS} nav { width: ${nav}px; } main { margin-left: ${nav}px; }</style></head>
<body><nav><p>Brief</p></nav><main><h1>Projects</h1>${list ? ROWS : LANDING}</main>${OPEN[detail]}
<script>document.querySelectorAll('main a').forEach((a) => a.addEventListener('click', (e) => { e.preventDefault(); ${SHOW[detail]} }));</script>
</body></html>
`;

export default [
  { rule: 'design.diversity', kind: 'red', name: 'a sidebar 20 px wider, with the same side panel', designs: [{ nav: 240, detail: 'side' }, { nav: 260, detail: 'side' }].map(design) },
  {
    rule: 'design.diversity', kind: 'red', name: 'a landing page with no list in main, beside a side panel design',
    designs: [{ nav: 240, detail: 'side' }, { nav: 260, detail: 'side', list: false }].map(design),
    found: /^no list row in main at \S+\/\d+-b\.html, so where detail opens was not measured$/,
    fix: 'pass a URL whose main shows a list, table or feed, such as the page that lists the records',
  },
  {
    rule: 'design.diversity', kind: 'red', name: 'a list whose first row opens nothing, beside a side panel design',
    designs: [{ nav: 240, detail: 'side' }, { nav: 260, detail: 'nothing' }].map(design),
    found: /^clicking the first row of main's first list at \S+\/\d+-b\.html showed nothing new, so where detail opens was not measured$/,
    fix: "pass a URL where clicking the first row of main's first list opens that row's detail",
  },
  { rule: 'design.diversity', kind: 'green', name: 'the same landmarks, with detail in an overlay', designs: [{ nav: 240, detail: 'side' }, { nav: 240, detail: 'overlay' }].map(design) },
  { rule: 'design.diversity', kind: 'green', name: 'a sidebar 200 px wider, with the same side panel', designs: [{ nav: 240, detail: 'side' }, { nav: 440, detail: 'side' }].map(design) },
];
