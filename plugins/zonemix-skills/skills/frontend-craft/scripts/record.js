// Installed by the audit driver before any page script. Records layout shifts, the largest contentful paint, slow events,
// and the loading states the page passes through, in window.__uiGates for scripts/lib/drive.mjs to read.
(() => {
  const rec = { shifts: [], lcp: 0, events: [], chain: null, emptySeen: null };
  window.__uiGates = rec;
  const describe = (el) => {
    if (!el || el.nodeType !== 1) return null;
    const cls = (el.getAttribute('class') || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map((c) => '.' + c).join('');
    return el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + cls;
  };
  const observe = (type, fn, extra = {}) => {
    try { new PerformanceObserver((list) => list.getEntries().forEach(fn)).observe({ type, buffered: true, ...extra }); } catch { /* entry type unsupported */ }
  };
  const moveOf = ({ previousRect: a, currentRect: b }) => Math.max(Math.abs(b.x - a.x), Math.abs(b.y - a.y), Math.abs(b.width - a.width), Math.abs(b.height - a.height));
  observe('layout-shift', (e) => rec.shifts.push({
    value: e.value, recent: e.hadRecentInput, at: Math.round(e.startTime), from: (e.sources || []).map((s) => describe(s.node)).filter(Boolean),
    moved: Math.round(Math.max(0, ...(e.sources || []).map(moveOf))),
  }));
  observe('largest-contentful-paint', (e) => { rec.lcp = Math.max(rec.lcp, Math.round(e.renderTime || e.loadTime || e.startTime)); });
  observe('event', (e) => rec.events.push({ name: e.name, duration: Math.round(e.duration), target: describe(e.target) }), { durationThreshold: 16 });

  const shown = (el) => el.isConnected && el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible';
  const pulsing = () => document.getAnimations().filter((a) => a.playState === 'running' && a.effect?.getComputedTiming().iterations === Infinity)
    .map((a) => a.effect.target).filter((el) => el && el.nodeType === 1 && !el.textContent.trim());
  // A saving button sets aria-busy and turns its spinner in place, which is no skeleton.
  const inButton = (el) => el.closest('button, [role=button], [role=menuitem]') !== null;
  const skeletons = () => new Set([...document.querySelectorAll('[aria-busy=true], [data-skeleton]'), ...pulsing()].filter((el) => shown(el) && !inButton(el)));
  const live = new Set();
  let removed = false;
  const sample = () => {
    const now = skeletons();
    for (const el of live) if (!now.has(el)) { live.delete(el); removed = true; }
    for (const el of now) {
      if (live.has(el)) continue;
      if (removed && !rec.chain) rec.chain = { at: Math.round(performance.now()), element: describe(el) };
      live.add(el);
    }
    if (!rec.emptySeen) {
      const empty = [...document.querySelectorAll('[data-empty], [data-state=empty]')].find(shown);
      if (empty) rec.emptySeen = { at: Math.round(performance.now()), element: describe(empty) };
    }
  };
  rec.emptyNow = () => [...document.querySelectorAll('[data-empty], [data-state=empty]')].some(shown);
  rec.sample = sample;
  new MutationObserver(sample).observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['aria-busy', 'data-skeleton', 'data-empty', 'data-state', 'hidden', 'class', 'style'] });
  document.addEventListener('DOMContentLoaded', sample);
})();
