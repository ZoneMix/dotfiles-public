// App fixtures for the layout and behaviour checks: each red trips exactly its rule, and each green is a near miss.
const list = (n) => `<ul>${Array.from({ length: n }, (_, i) => `<li>Scope ${i + 1}</li>`).join('')}</ul>`;
const STRETCH = '.row { position: relative; } .row a::after { content: ""; position: absolute; inset: 0; }';
const CUE = '<span data-row-cue aria-hidden="true">\u203A</span>';

export default [
  { rule: 'layout.fold', kind: 'red', name: 'the h1 below the fold', html: '<div style="height: 800px"></div><h1>Projects</h1>' },
  { rule: 'layout.fold', kind: 'red', name: 'the first item below the fold', html: `<h1>Projects</h1><div style="height: 760px"></div>${list(2)}` },
  { rule: 'layout.fold', kind: 'green', name: 'h1 and first item on screen, the rest below', html: `<h1>Projects</h1>${list(2)}<div style="height: 1200px"></div>` },
  { rule: 'layout.sibling-size', kind: 'red', name: 'a shorter button beside another', html: '<div style="display: flex; gap: 8px"><button>Save changes</button><button style="height: 32px; padding: 4px 16px">Discard draft</button></div>' },
  { rule: 'layout.sibling-size', kind: 'green', name: 'an input and a button of 1 height, and stacked buttons of 2', html: '<div style="display: flex; gap: 8px"><input aria-label="Scope" value="Hosts"><button>Save scope</button></div><div><button>Save changes</button><br><button style="height: 32px; padding: 4px 16px">Discard draft</button></div>' },
  { rule: 'layout.container-width', kind: 'red', name: 'a measure on body text', html: '<p style="max-width: 40ch">The agent found 3 hosts that answer on the scanned port, and 2 that do not answer at all</p>' },
  { rule: 'layout.container-width', kind: 'green', name: 'a capped card and a capped form', html: '<div class="card" style="max-width: 320px"><p>The agent found 3 hosts that answer on the scanned port</p></div><form><p style="max-width: 40ch">The agent found 3 hosts that answer on the scanned port, and 2 that do not answer</p></form>' },
  { rule: 'behavior.show-more', kind: 'red', name: '30 rows with no cap', html: list(30) },
  { rule: 'behavior.show-more', kind: 'green', name: '30 rows with Show more', html: `${list(30)}<button>Show more</button>` },
  { rule: 'behavior.show-more', kind: 'green', name: '25 rows', html: list(25) },
  { rule: 'behavior.row-click', kind: 'red', name: 'a link that covers only its text', html: '<ul><li><a href="#a">Scope</a> <span>3 hosts</span></li></ul>' },
  { rule: 'behavior.row-click', kind: 'red', name: 'a stretched link with no resting cue', css: `${STRETCH} .row a { text-decoration: none; }`, html: '<ul><li class="row"><a href="#a">Scope</a> <span>3 hosts</span></li></ul>' },
  { rule: 'behavior.row-click', kind: 'green', name: 'a stretched link with a cue', css: `${STRETCH} .row a { text-decoration: none; }`, html: `<ul><li class="row"><a href="#a">Scope</a> <span>3 hosts</span> ${CUE}</li></ul>` },
  { rule: 'behavior.row-click', kind: 'green', name: 'links in a nav list', html: '<nav><ul><li><a href="#a">Scope</a> <span>3 hosts</span></li></ul></nav>' },
  { rule: 'behavior.one-primary', kind: 'red', name: '2 filled buttons in a view', html: '<div><button class="primary">Create project</button> <button class="primary">Import project</button></div>' },
  { rule: 'behavior.one-primary', kind: 'green', name: '1 filled button in the page and 1 in a dialog', html: '<div><button class="primary">Create project</button> <button>Import project</button></div><dialog open><button class="primary">Save scope</button></dialog>' },
  { rule: 'behavior.no-nested-modals', kind: 'red', name: '2 modals open at once', html: '<dialog id="a"><p>Settings</p></dialog><dialog id="b"><p>Details</p></dialog>', script: "document.getElementById('a').showModal(); document.getElementById('b').showModal();" },
  { rule: 'behavior.no-nested-modals', kind: 'green', name: '1 modal and 1 closed dialog', html: '<dialog id="a"><p>Settings</p></dialog><dialog id="b"><p>Details</p></dialog>', script: "document.getElementById('a').showModal();" },
];
