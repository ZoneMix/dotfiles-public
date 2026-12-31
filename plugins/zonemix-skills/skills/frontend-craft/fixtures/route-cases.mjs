// A hash-routed app the audit visits route by route in 1 page. Each route's page trips 1 rule, so a finding names the page it came from.
// The first route keeps its hash, as an unsaved-form guard does, so a hash change made in place leaves its page up.
const ROUTES = {
  '#/first': '<button>Submit</button>',
  '#/second': '<p>OPEN FINDINGS</p>',
};

export const script = `const ROUTES = ${JSON.stringify(ROUTES)};
const draw = () => { document.querySelector('main').innerHTML = ROUTES[location.hash] ?? ''; };
addEventListener('hashchange', (e) => { if (new URL(e.oldURL).hash === '#/first') history.replaceState(null, '', '#/first'); draw(); });
if (location.hash === '#/old') history.replaceState(null, '', '#/first');
draw();`;

export const routes = [
  { hash: '#/first', rule: 'text.button-label' },
  { hash: '#/second', rule: 'text.uppercase' },
];

export const redirect = { hash: '#/old', error: /#\/old.*shows .*#\/first/ };
