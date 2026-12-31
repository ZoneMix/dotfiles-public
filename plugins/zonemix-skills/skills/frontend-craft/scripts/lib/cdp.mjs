// A small Chrome DevTools Protocol client: 1 headless Chrome for Testing from the Playwright cache, 1 page, no npm packages.
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

const BUILDS = [
  ['chrome-mac-arm64', 'Google Chrome for Testing.app', 'Contents', 'MacOS', 'Google Chrome for Testing'],
  ['chrome-mac', 'Google Chrome for Testing.app', 'Contents', 'MacOS', 'Google Chrome for Testing'],
  ['chrome-linux64', 'chrome'],
  ['chrome-linux', 'chrome'],
];

function chromeBinary() {
  if (process.env.UI_GATES_CHROME) return process.env.UI_GATES_CHROME;
  const caches = [process.env.PLAYWRIGHT_BROWSERS_PATH, join(process.env.HOME, 'Library/Caches/ms-playwright'), join(process.env.HOME, '.cache/ms-playwright')].filter(Boolean);
  for (const cache of caches.filter(existsSync)) {
    for (const dir of readdirSync(cache).filter((d) => /^chromium-\d+$/.test(d)).sort().reverse()) {
      const bin = BUILDS.map((parts) => join(cache, dir, ...parts)).find(existsSync);
      if (bin) return bin;
    }
  }
  throw new Error(`no Chrome for Testing in ${caches.join(' or ')}; install Playwright's chromium once, or set UI_GATES_CHROME to a Chrome binary`);
}

// A page is on the asked route when its path matches and, if a hash was asked for, its hash route before any ? matches.
// A hash the page adds on its own, as a deck or a default route does, is still that route.
function sameRoute(asked, shown) {
  const [a, s] = [new URL(asked), new URL(shown)];
  const hashRoute = (u) => u.hash.split('?')[0];
  return a.origin === s.origin && a.pathname === s.pathname && (!a.hash || hashRoute(a) === hashRoute(s));
}

async function connect(profile) {
  const until = Date.now() + 30000;
  while (Date.now() < until) {
    await sleep(150);
    const file = join(profile, 'DevToolsActivePort');
    if (!existsSync(file)) continue;
    const port = readFileSync(file, 'utf8').split('\n')[0].trim();
    try {
      const target = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((t) => t.type === 'page');
      if (!target) continue;
      const ws = new WebSocket(target.webSocketDebuggerUrl);
      await new Promise((ok, fail) => { ws.onopen = ok; ws.onerror = fail; });
      return ws;
    } catch { await sleep(100); }
  }
  throw new Error('Chrome did not open its debugging port within 30 s');
}

// Opens 1 headless browser with 1 page. scratch is where its throwaway profile lives.
export async function openBrowser({ scratch = tmpdir() } = {}) {
  const profile = mkdtempSync(join(scratch, 'ui-gates-chrome-'));
  const proc = spawn(chromeBinary(), [
    '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', '--no-default-browser-check',
    '--disable-extensions', '--disable-background-networking', '--disable-component-update', '--disable-sync', '--mute-audio',
    '--allow-file-access-from-files', 'about:blank',
  ], { stdio: 'ignore', detached: true });
  const stop = () => { try { process.kill(-proc.pid, 'SIGKILL'); } catch { /* already stopped */ } rmSync(profile, { recursive: true, force: true }); };
  process.once('exit', stop);
  const ws = await connect(profile).catch((e) => { stop(); throw e; });
  let id = 0;
  const waiting = new Map();
  const listeners = new Set();
  ws.onmessage = ({ data }) => {
    const msg = JSON.parse(data);
    if (msg.id && waiting.has(msg.id)) {
      const { ok, fail } = waiting.get(msg.id);
      waiting.delete(msg.id);
      if (msg.error) fail(new Error(msg.error.message)); else ok(msg.result);
    } else if (msg.method) listeners.forEach((fn) => fn(msg));
  };
  const send = (method, params = {}) => new Promise((ok, fail) => { id += 1; waiting.set(id, { ok, fail }); ws.send(JSON.stringify({ id, method, params })); });
  const once = (match, ms) => new Promise((ok) => {
    const fn = (msg) => { if (match(msg)) { listeners.delete(fn); ok(true); } };
    listeners.add(fn);
    setTimeout(() => { listeners.delete(fn); ok(false); }, ms);
  });
  await send('Page.enable');
  await send('Page.setLifecycleEventsEnabled', { enabled: true });
  await send('Runtime.enable');
  // Headless Chrome can hold a frame back until the next input, and an event's duration runs to the paint that ends it.
  // The FPS counter draws every frame, as a display does, so a duration measures the page and not the wait for input.
  await send('DOM.enable');
  await send('Overlay.enable');
  await send('Overlay.setShowFPSCounter', { show: true });

  const evaluate = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
    return r.result.value;
  };
  // A hash change inside the open page lets that page refuse the route or render it late, so every open loads a new document.
  const load = async (target) => {
    const events = [];
    const fn = (msg) => { if (msg.method === 'Page.lifecycleEvent' && msg.params.name === 'load') events.push(msg.params.loaderId); };
    listeners.add(fn);
    try {
      const { loaderId, errorText } = await send('Page.navigate', { url: target });
      if (errorText) throw new Error(`${target} did not load: ${errorText}`);
      if (!loaderId) throw new Error(`${target} opened as a hash change in the page already open, not as a new document`);
      if (!events.includes(loaderId) && !(await once((m) => m.method === 'Page.lifecycleEvent' && m.params.name === 'load' && m.params.loaderId === loaderId, 30000))) {
        throw new Error(`${target} did not fire load within 30 s`);
      }
    } finally { listeners.delete(fn); }
  };
  const open = async (url, { width = 1280, height = 800, reducedMotion = false, settle = 1500 } = {}) => {
    await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
    await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: reducedMotion ? 'reduce' : 'no-preference' }] });
    await load('about:blank');
    await load(url);
    await evaluate('document.fonts.ready.then(() => true)');
    await sleep(settle);
    const shown = await evaluate('location.href');
    if (!sameRoute(url, shown)) throw new Error(`${url}: the page shows ${shown}, another route, so its findings would be filed under the wrong route; audit the URL the app lands on`);
  };
  const close = async () => {
    await Promise.race([send('Browser.close').catch(() => null), sleep(2000)]);
    stop();
    process.removeListener('exit', stop);
  };
  // Runs source in every document before its own scripts, until the returned function removes it.
  const addInitScript = async (source) => {
    const { identifier } = await send('Page.addScriptToEvaluateOnNewDocument', { source });
    return () => send('Page.removeScriptToEvaluateOnNewDocument', { identifier });
  };
  // Holds each response whose URL contains pattern until delayMs after its request left, so data arrives at a fixed time.
  // Returns a function that stops holding.
  const holdResponses = async (pattern, delayMs) => {
    const sent = new Map();
    const urlPattern = `*${pattern}*`;
    const fn = async ({ method, params }) => {
      if (method !== 'Fetch.requestPaused') return;
      const atResponse = params.responseStatusCode !== undefined || params.responseErrorReason !== undefined;
      if (!atResponse) {
        sent.set(params.networkId ?? params.requestId, Date.now());
        await send('Fetch.continueRequest', { requestId: params.requestId, interceptResponse: true }).catch(() => null);
        return;
      }
      const start = sent.get(params.networkId ?? params.requestId) ?? Date.now();
      await sleep(Math.max(0, delayMs - (Date.now() - start)));
      await send('Fetch.continueResponse', { requestId: params.requestId }).catch(() => send('Fetch.continueRequest', { requestId: params.requestId }).catch(() => null));
    };
    listeners.add(fn);
    await send('Fetch.enable', { patterns: [{ urlPattern, requestStage: 'Request' }] });
    return async () => { listeners.delete(fn); await send('Fetch.disable').catch(() => null); };
  };
  const mouse = async (type, x, y) => {
    if (type === 'click') {
      await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
      await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
      await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
    } else await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
  };
  return { open, evaluate, close, addInitScript, holdResponses, mouse };
}
