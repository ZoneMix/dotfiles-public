// Text, type and colour checks of the runtime audit: check-ui.js calls it with its helpers, as `(${core})(opts, ${text}, ...)`.
(({ root, flag, shown, machine, elements, textNodes, copyNodes, paint, coloured, px, ownText, words, sourceOf, hue, backdrop, over, chroma, fourSided, CONTROL }) => {
  const UNUSUAL = /[¶§†‡※⁂❖]/u;
  const BOAST = /(?<![\p{L}\d])\d[\d,.]*\+\s*\p{L}|(?<![\p{L}\d])\d[\d,.]*\s*(?:x|×|%)\s+(?:faster|quicker|better|more|less|fewer|cheaper|smaller|bigger|higher|lower)\b/iu;
  const NUMBER = /^[-+−~]?[\d][\d.,:%]*$/u;
  const ROWS = 'li, tr, [role=row], [role=listitem]';
  const COLLECTION = 'ul, ol, tbody, table, [role=list], [role=grid], [role=table], [role=rowgroup]';
  const NOT_COLLECTION = 'nav, [role=navigation], [role=menu], [role=menubar], [role=listbox], [role=tablist]';
  const BUTTONISH = 'button, [role=button], input[type=submit], input[type=button], input[type=reset], a[href]';
  const blockOf = (el) => { let n = el; while (n.parentElement && n !== root && /^inline/.test(getComputedStyle(n).display)) n = n.parentElement; return n; };
  const iconSized = (el) => { const r = el.getBoundingClientRect(); return !el.textContent.trim() && r.width <= 16 && r.height <= 16; };
  const filledOver = (el) => {
    const bg = paint(getComputedStyle(el).backgroundColor);
    if (!bg || bg.a <= 0.05) return null;
    const under = backdrop(el.parentElement);
    const top = over(bg, under);
    return Math.max(Math.abs(top.r - under.r), Math.abs(top.g - under.g), Math.abs(top.b - under.b)) > 4 ? top : null;
  };
  const shortLabel = (el) => {
    const t = el.textContent.trim();
    const n = words(t).length;
    return n >= 1 && n <= 3 && t.length <= 24;
  };
  const badgeBox = (el) => {
    if (el === root || el.closest(`${CONTROL}, a[href], h1, h2, h3, h4, h5, h6`) || machine(el) || !shortLabel(el)) return false;
    const r = el.getBoundingClientRect();
    if (!r.height || r.height > 32 || r.width > 240) return false;
    return Boolean(filledOver(el)) || fourSided(getComputedStyle(el));
  };
  const tintMark = (el) => shortLabel(el) && !machine(el) && coloured(paint(getComputedStyle(el).color))
    && Boolean(el.querySelector('svg, img') || el.previousElementSibling?.matches('svg, img') || el.nextElementSibling?.matches('svg, img'));
  const clusters = (hues) => hues.reduce((out, h) => (out.some((c) => Math.min(Math.abs(c - h), 360 - Math.abs(c - h)) <= 20) ? out : [...out, h]), []);

  const checks = {
    'text.unusual-chars': ['app deck', () => {
      for (const n of copyNodes()) if (!machine(n.parentElement) && UNUSUAL.test(n.textContent)) flag('text.unusual-chars', n.parentElement, `"${UNUSUAL.exec(n.textContent)[0]}" in text`);
      for (const el of elements()) {
        if (machine(el)) continue;
        for (const pseudo of ['::before', '::after']) {
          const c = getComputedStyle(el, pseudo).content;
          if (UNUSUAL.test(c)) flag('text.unusual-chars', el, `${pseudo} content ${c}`);
        }
      }
    }],
    'text.invented-metrics': ['app deck', () => {
      for (const n of copyNodes()) {
        if (machine(n.parentElement)) continue;
        const block = blockOf(n.parentElement);
        const hit = BOAST.exec(block.textContent.replace(/\s+/g, ' '));
        if (hit) flag('text.invented-metrics', block, `"${hit[0]}" reads as a boast`);
      }
    }],
    'text.eyebrow': ['app deck', () => {
      for (const h of root.querySelectorAll('h1, h2')) {
        if (!shown(h)) continue;
        let label = h.previousElementSibling;
        if (!label && h.parentElement !== root) label = h.parentElement.previousElementSibling;
        if (!label || !shown(label) || !label.textContent.trim() || words(label.textContent).length > 6) continue;
        if (label.closest('nav, [role=navigation]') || label.matches(BUTTONISH) || label.querySelector(BUTTONISH)) continue;
        const a = label.getBoundingClientRect();
        const b = h.getBoundingClientRect();
        if (a.bottom > b.top + 2 || b.top - a.bottom > 24 || a.right <= b.left || a.left >= b.right) continue;
        const ls = getComputedStyle(label);
        const size = px(ls.fontSize);
        const tracked = px(ls.letterSpacing) >= 0.05 * size;
        if (tracked || size < 0.7 * px(getComputedStyle(h).fontSize)) flag('text.eyebrow', label, `${tracked ? 'tracked' : 'small'} label "${label.textContent.trim().slice(0, 30)}" above the ${h.tagName.toLowerCase()}`);
      }
    }],
    'text.input-one-label': ['app', () => {
      for (const el of root.querySelectorAll('input, select, textarea, [role=textbox], [role=combobox]')) {
        if (!shown(el) || el.getAttribute('aria-invalid') === 'true') continue;
        if (el.getAttribute('aria-description')) flag('text.input-one-label', el, `aria-description "${el.getAttribute('aria-description').slice(0, 30)}" with no error`);
        for (const id of (el.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean)) {
          const target = document.getElementById(id);
          if (target && shown(target) && target.textContent.trim() && !target.closest('[role=alert], [data-error]')) flag('text.input-one-label', el, `description "${target.textContent.trim().slice(0, 30)}" with no error`);
        }
      }
    }],
    'type.font-sizes': ['app', () => {
      const view = new Map();
      const parts = new Map();
      for (const n of textNodes()) {
        const el = n.parentElement;
        if (machine(el)) continue;
        const size = Math.round(px(getComputedStyle(el).fontSize) * 2) / 2;
        if (!view.has(size)) view.set(size, el);
        const part = sourceOf(el)?.replace(/:\d+(?::\d+)?$/, '');
        if (!part) continue;
        if (!parts.has(part)) parts.set(part, new Map());
        if (!parts.get(part).has(size)) parts.get(part).set(size, el);
      }
      const list = (m) => [...m.keys()].sort((a, b) => a - b).join(', ');
      if (view.size > 5) flag('type.font-sizes', root, `${view.size} font sizes in the view: ${list(view)} px`);
      for (const [part, sizes] of parts) if (sizes.size > 3) flag('type.font-sizes', [...sizes.values()][0], `${sizes.size} font sizes in ${part}: ${list(sizes)} px`);
    }],
    'less.badge-exception': ['app', () => {
      for (const el of elements()) if (badgeBox(el) && !badgeBox(el.parentElement)) flag('less.badge-exception', el, 'a filled or boxed badge');
      for (const list of root.querySelectorAll(COLLECTION)) {
        if (!shown(list) || list.closest(NOT_COLLECTION)) continue;
        const rows = [...list.children].filter((r) => r.matches(ROWS) && shown(r));
        if (rows.length < 3) continue;
        const marked = rows.filter((r) => [...r.querySelectorAll('*')].some((el) => shown(el) && (badgeBox(el) || tintMark(el))));
        if (marked.length === rows.length) flag('less.badge-exception', list, `a badge on all ${rows.length} rows`);
      }
    }],
    'colour.text-and-icons': ['app', () => {
      for (const el of elements()) {
        if (el === root || el === document.body || el.matches(BUTTONISH) || el.closest(BUTTONISH) || iconSized(el) || badgeBox(el)) continue;
        const fill = filledOver(el);
        if (fill && chroma(fill) > 0.03) flag('colour.text-and-icons', el, `chromatic fill ${getComputedStyle(el).backgroundColor}`);
      }
      for (const n of textNodes()) {
        const el = n.parentElement;
        if (machine(el) || el.closest('[data-live]') || !coloured(paint(getComputedStyle(el).color))) continue;
        const t = n.textContent.trim();
        if (el.closest('h1, h2, h3, h4, h5, h6, [role=heading]')) flag('colour.text-and-icons', el, `coloured heading text ${getComputedStyle(el).color}`);
        else if (NUMBER.test(t)) flag('colour.text-and-icons', el, `coloured number "${t}"`);
        else if (el.matches('p') && words(ownText(el)).length >= 8) flag('colour.text-and-icons', el, `coloured prose ${getComputedStyle(el).color}`);
      }
      for (const row of root.querySelectorAll(ROWS)) {
        if (!shown(row)) continue;
        const hues = [];
        for (const el of [row, ...row.querySelectorAll('*')].filter(shown)) {
          const s = getComputedStyle(el);
          const paints = [ownText(el) ? s.color : null, el instanceof SVGElement ? s.fill : null, el instanceof SVGElement ? s.stroke : null, filledOver(el) ? s.backgroundColor : null];
          for (const css of paints) { const c = paint(css); if (coloured(c)) hues.push(hue(c)); }
        }
        const n = clusters(hues).length;
        if (n > 2) flag('colour.text-and-icons', row, `${n} hues in 1 row`);
      }
    }],
  };
  return { checks };
})
