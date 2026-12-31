// The deck profile of the runtime audit: check-ui.js calls it with its helpers, as `(${core})(opts, ${deck})`.
(({ root, opts, flag, shown, machine, elements, textNodes, paint, coloured, colours, px, ownText, words, iconName, SHAPES }) => {
  const GEOMETRY = 'path, line, polyline, polygon, rect, circle, ellipse, text, image, use';
  const union = (rects) => rects.filter((r) => r.width > 0 || r.height > 0).reduce((u, r) => (u
    ? { left: Math.min(u.left, r.left), top: Math.min(u.top, r.top), right: Math.max(u.right, r.right), bottom: Math.max(u.bottom, r.bottom) }
    : { left: r.left, top: r.top, right: r.right, bottom: r.bottom }), null);
  const inkRects = (el) => {
    if (el.matches('img, canvas, video')) return [el.getBoundingClientRect()];
    if (el instanceof SVGSVGElement) {
      const box = el.getBoundingClientRect();
      return [...el.querySelectorAll(GEOMETRY)].filter((g) => shown(g) && !g.parentElement.closest('text')).map((g) => g.getBoundingClientRect())
        .filter((r) => r.width * r.height < 0.9 * box.width * box.height);
    }
    const out = [];
    const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
      if (!n.textContent.trim() || n.parentElement.closest('svg') || !shown(n.parentElement)) continue;
      const range = document.createRange();
      range.selectNodeContents(n);
      out.push(...range.getClientRects());
    }
    for (const media of el.querySelectorAll('img, canvas, video, svg')) if (shown(media) && !media.parentElement.closest('svg')) out.push(...inkRects(media));
    return out;
  };
  const inkBox = (el) => union(inkRects(el));
  const WARNING_NAME = /alert-triangle|triangle-alert|exclamation-triangle|\bwarning\b/i;
  function slideNote() {
    const notes = root.querySelector('aside.notes');
    const blocks = notes ? [...notes.querySelectorAll('p, li')] : [];
    const aside = blocks.length ? blocks.map((b) => b.textContent.trim()).join('\n\n') : notes?.textContent;
    const table = typeof NOTES === 'undefined' ? null : NOTES;
    return aside || (table && table[(opts.slideIndex ?? 0) + 1]) || '';
  }
  const checks = {
    'deck.canvas': ['deck', () => {
      if (root.offsetWidth !== 1920 || root.offsetHeight !== 1080) flag('deck.canvas', root, `slide box is ${root.offsetWidth} by ${root.offsetHeight}`);
    }],
    'deck.headline': ['deck', () => {
      const h = root.querySelector('h1, h2');
      if (!h || !shown(h)) flag('deck.headline', root, 'no h1 or h2');
      else if (px(getComputedStyle(h).fontSize) < 76) flag('deck.headline', h, `headline ${getComputedStyle(h).fontSize}`);
    }],
    'deck.visual': ['deck', () => {
      if (root.dataset.kind === 'title') return;
      const slide = root.getBoundingClientRect();
      const head = root.querySelector('h1, h2');
      const top = head && shown(head) ? head.getBoundingClientRect().bottom : slide.top;
      const height = slide.bottom - top;
      const outer = [...root.querySelectorAll('svg, canvas, img, video, table, [data-visual]')].filter((el) => shown(el) && !el.parentElement.closest('svg, [data-visual], table'));
      const spans = outer.map((el) => {
        const r = inkBox(el);
        if (!r || height <= 0) return [0, 0];
        const w = Math.max(0, Math.min(r.right, slide.right) - Math.max(r.left, slide.left));
        const h = Math.max(0, Math.min(r.bottom, slide.bottom) - Math.max(r.top, top));
        return [w / slide.width, h / height];
      });
      const [w, h] = spans.reduce((best, s) => (Math.max(...s) > Math.max(...best) ? s : best), [0, 0]);
      if (w < 0.75 && h < 0.75) flag('deck.visual', root, `main visual's drawn extent spans ${Math.round(w * 100)} percent of the width and ${Math.round(h * 100)} percent of the height below the title`);
    }],
    'deck.caption': ['deck', () => {
      const headline = root.querySelector('h1, h2');
      for (const el of elements()) {
        if (el.closest('h1, h2') || el === headline || machine(el)) continue;
        const t = ownText(el);
        const w = words(t);
        if (w.length > 6 || (w.length >= 4 && /\.$/.test(t))) flag('deck.caption', el, `${w.length} words: "${t.slice(0, 40)}"`);
      }
    }],
    'deck.big-number': ['deck', () => {
      for (const n of textNodes()) {
        const el = n.parentElement;
        if (el.closest('h1, h2')) continue;
        if (/^[-+~]?[\d.,]+\s*(?:%|x|×|\+|k|m|b|ms|s)?$/i.test(n.textContent.trim()) && px(getComputedStyle(el).fontSize) >= 48) flag('deck.big-number', el, `${n.textContent.trim()} at ${getComputedStyle(el).fontSize}`);
      }
    }],
    'deck.title-colour': ['deck', () => {
      const h = root.querySelector('h1, h2');
      if (!h) return;
      const inks = new Set([h, ...h.querySelectorAll('*')].filter((el) => ownText(el)).map((el) => getComputedStyle(el).color));
      if (inks.size > 1) flag('deck.title-colour', h, `headline uses ${inks.size} colours: ${[...inks].join(', ')}`);
    }],
    'deck.one-accent': ['deck', () => {
      const accents = new Map();
      for (const el of elements()) {
        const s = getComputedStyle(el);
        const painted = [ownText(el) && (el instanceof SVGElement ? s.fill : s.color), s.backgroundColor, px(s.borderTopWidth) || px(s.borderLeftWidth) ? s.borderTopColor : null, el instanceof SVGElement && el.matches(SHAPES) ? s.fill : null, el instanceof SVGElement && s.stroke !== 'none' ? s.stroke : null];
        for (const css of painted) {
          const c = paint(css || null);
          if (coloured(c)) accents.set([c.r, c.g, c.b].map((v) => Math.round(v / 8) * 8).join(','), el);
        }
      }
      if (accents.size > 1) flag('deck.one-accent', root, `${accents.size} accent colours: rgb ${[...accents.keys()].join(' and rgb ')}`);
    }],
    'deck.shadow': ['deck', () => {
      for (const el of elements()) {
        const s = getComputedStyle(el);
        if (colours(s.boxShadow).some((c) => c.a > 0) || /drop-shadow/.test(s.filter)) flag('deck.shadow', el, `shadow ${s.boxShadow !== 'none' ? s.boxShadow : s.filter}`);
      }
    }],
    'deck.warning-icon': ['deck', () => {
      for (const el of elements()) if (WARNING_NAME.test(iconName(el)) && !(el.parentElement && WARNING_NAME.test(iconName(el.parentElement)))) flag('deck.warning-icon', el, `icon named ${iconName(el).slice(0, 60)}`);
      for (const n of textNodes()) if (/\u26A0/.test(n.textContent)) flag('deck.warning-icon', n.parentElement, 'warning character');
    }],
    'deck.edge-words': ['deck', () => {
      for (const svg of root.querySelectorAll('svg')) {
        const nodes = [...svg.querySelectorAll('rect, circle, ellipse, polygon, foreignObject')].map((s) => s.getBBox());
        const points = [...svg.querySelectorAll('line, polyline, path')].flatMap((p) => {
          const len = p.getTotalLength();
          return Array.from({ length: Math.ceil(len / 8) + 1 }, (_, i) => p.getPointAtLength(Math.min(len, i * 8)));
        });
        for (const t of svg.querySelectorAll('text')) {
          if (!shown(t) || !t.textContent.trim()) continue;
          const b = t.getBBox();
          const cx = b.x + b.width / 2, cy = b.y + b.height / 2;
          if (nodes.some((n) => cx >= n.x && cx <= n.x + n.width && cy >= n.y && cy <= n.y + n.height)) continue;
          const near = points.some((p) => p.x >= b.x - 12 && p.x <= b.x + b.width + 12 && p.y >= b.y - 12 && p.y <= b.y + b.height + 12);
          if (near || t.querySelector('textPath')) flag('deck.edge-words', t, `label "${t.textContent.trim().slice(0, 30)}" on an edge`);
        }
      }
    }],
    'deck.notes': ['deck', () => {
      if (!slideNote().trim()) flag('deck.notes', root, `slide ${(opts.slideIndex ?? 0) + 1} has no speaker note`);
    }],
  };
  return { checks, note: slideNote };
})
