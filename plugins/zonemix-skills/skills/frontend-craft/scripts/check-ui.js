// The runtime UI audit: 1 function any driver injects and calls, such as `(${source})({ profile: 'app' })`.
// The deck profile also passes check-deck.js: `(${source})({ profile: 'deck' }, ${deck})`.
// It returns JSON findings keyed by rule ids from rules.jsonl; scripts/audit.mjs adds each rule's fix.
((opts = {}, ...plugins) => {
  const profile = opts.profile === 'deck' ? 'deck' : 'app';
  const only = opts.rules ? new Set(opts.rules) : null;
  const MACHINE = 'code, samp, kbd, pre';
  const SKIP = 'script, style, noscript, template, aside.notes';
  const slides = profile === 'deck' ? [...document.querySelectorAll(opts.slide || 'section.slide, [data-slide]')] : [];
  const root = profile === 'deck' ? slides[opts.slideIndex ?? 0] : document.body;
  const findings = [];
  const flagged = new Map();

  const shown = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility === 'visible' && !el.closest('[hidden]');
  const machine = (el) => Boolean(el.closest(MACHINE));
  const theirs = (el) => Boolean(el.closest('[data-user-content]'));
  const nameOf = (el) => {
    const cls = (el.getAttribute('class') || '').trim().split(/\s+/).filter(Boolean).slice(0, 2).map((c) => '.' + c).join('');
    return el.tagName.toLowerCase() + (el.id ? '#' + el.id : '') + cls;
  };
  const sourceOf = (el) => {
    for (let n = el; n; n = n.parentElement) {
      const loc = n.__svelte_meta?.loc;
      if (loc) return `${loc.file}:${loc.line}`;
      const stamp = n.getAttribute?.('data-source');
      if (stamp) return stamp;
    }
    return null;
  };
  const flag = (rule, el, found) => {
    const seen = flagged.get(rule) || new Set();
    if (el && seen.has(el)) return;
    if (el) seen.add(el);
    flagged.set(rule, seen);
    const text = el ? (el.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 40) : '';
    findings.push({ rule, element: el ? nameOf(el) : null, text, source: el ? sourceOf(el) : null, found });
  };
  const elements = () => [root, ...root.querySelectorAll('*')].filter((el) => !el.closest(SKIP) && shown(el));
  const textNodes = () => {
    const out = [];
    const walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
      const el = n.parentElement;
      if (n.textContent.trim() && el && !el.closest(SKIP) && shown(el)) out.push(n);
    }
    return out;
  };
  const copyNodes = () => textNodes().filter((n) => !theirs(n.parentElement));

  const paint = (() => {
    const ctx = Object.assign(document.createElement('canvas'), { width: 1, height: 1 }).getContext('2d', { willReadFrequently: true });
    const cache = new Map();
    return (css) => {
      if (!css || css === 'none' || css.startsWith('url(')) return null;
      if (!cache.has(css)) {
        ctx.clearRect(0, 0, 1, 1);
        ctx.fillStyle = '#000';
        ctx.fillStyle = css;
        ctx.fillRect(0, 0, 1, 1);
        const [r, g, b, a] = ctx.getImageData(0, 0, 1, 1).data;
        cache.set(css, { r, g, b, a: a / 255 });
      }
      return cache.get(css);
    };
  })();
  const lin = (v) => { const s = v / 255; return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4; };
  const oklab = (c) => {
    const [r, g, b] = [c.r, c.g, c.b].map(lin);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return { L: 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, A: 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, B: 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s };
  };
  const chroma = (c) => { const { A, B } = oklab(c); return Math.hypot(A, B); };
  const hue = (c) => { const { A, B } = oklab(c); return (Math.atan2(B, A) * 180 / Math.PI + 360) % 360; };
  const coloured = (c) => Boolean(c && c.a > 0.05 && chroma(c) > 0.03);
  const luminance = (c) => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  const ratio = (a, b) => { const x = luminance(a), y = luminance(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
  const over = (fg, bg) => ({ r: fg.r * fg.a + bg.r * (1 - fg.a), g: fg.g * fg.a + bg.g * (1 - fg.a), b: fg.b * fg.a + bg.b * (1 - fg.a), a: 1 });
  const colours = (value) => (value.match(/(?:rgba?|hsla?|oklch|oklab|lab|lch|hwb|color)\([^()]*(?:\([^()]*\)[^()]*)*\)|#[0-9a-f]{3,8}\b/gi) || []).map(paint).filter(Boolean);
  const px = (v) => parseFloat(v) || 0;

  const SHAPES = 'rect, circle, ellipse, path, polygon, polyline';
  const visibleBox = (el) => {
    const r = el.getBoundingClientRect();
    const box = { l: r.left, t: r.top, r: r.right, b: r.bottom };
    for (let n = el; n.parentElement && getComputedStyle(n).position !== 'fixed';) {
      n = n.parentElement;
      const s = getComputedStyle(n);
      const c = n.getBoundingClientRect();
      if (s.overflowX !== 'visible') { box.l = Math.max(box.l, c.left); box.r = Math.min(box.r, c.right); }
      if (s.overflowY !== 'visible') { box.t = Math.max(box.t, c.top); box.b = Math.min(box.b, c.bottom); }
    }
    return box.r > box.l && box.b > box.t ? box : null;
  };
  const surfaceBehind = (el) => {
    const v = visibleBox(el);
    const stack = v ? document.elementsFromPoint((v.l + v.r) / 2, (v.t + v.b) / 2) : [];
    for (const n of stack) {
      if ((n !== el && el.contains(n)) || n.closest?.('text')) continue;
      const s = getComputedStyle(n);
      if (n instanceof SVGElement && n.matches(SHAPES)) {
        const fill = paint(s.fill);
        if (fill && fill.a * px(s.fillOpacity || 1) > 0.5) return fill;
        continue;
      }
      if (s.backgroundImage !== 'none') return null;
      const bg = paint(s.backgroundColor);
      if (bg && bg.a > 0.5) return bg;
    }
    for (let n = el; n; n = n.parentElement) {
      const bg = paint(getComputedStyle(n).backgroundColor);
      if (bg && bg.a > 0.5) return bg;
    }
    return { r: 255, g: 255, b: 255, a: 1 };
  };
  const backdrop = (el) => {
    for (let n = el; n; n = n.parentElement) {
      const bg = paint(getComputedStyle(n).backgroundColor);
      if (bg && bg.a > 0.5) return over(bg, { r: 255, g: 255, b: 255, a: 1 });
    }
    return { r: 255, g: 255, b: 255, a: 1 };
  };
  const blended = (el) => {
    for (let n = el; n; n = n.parentElement) {
      const s = getComputedStyle(n);
      if (px(s.opacity) < 1 || s.filter !== 'none' || s.mixBlendMode !== 'normal') return true;
    }
    return false;
  };

  const SEPARATORS = ['·', '•', '∙', '⋅', '|', '—', '–'];
  const SPARKLE = /[✨✦✧]/u;
  const EMOJI = /\p{Emoji_Presentation}|\p{Extended_Pictographic}\uFE0F|\p{Regional_Indicator}/u;
  const BANNED_LABELS = new Set(['submit', 'ok', 'okay', 'confirm', 'yes', 'no', 'go', 'proceed', 'click here']);
  const KEY_TEXT = /[⌘⌥⇧⌃]|\b(?:ctrl|cmd|command|alt|option|opt|shift|meta|win|super)\s*\+\s*\S/i;
  const MONO = /^(?:monospace|ui-monospace)$|mono|code|courier|consolas|menlo|monaco|iosevka|inconsolata|hack\b/i;
  const UNWRAPPED_ID = /\b(?:\d{1,3}\.){3}\d{1,3}\b|\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b|\b(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{7,40}\b/i;
  const iconName = (el) => [el.getAttribute('class'), el.getAttribute('data-icon'), el.getAttribute('aria-label'), el.getAttribute('data-lucide')].filter(Boolean).join(' ');
  const firstFamily = (el) => getComputedStyle(el).fontFamily.split(',')[0].trim().replace(/^["']|["']$/g, '');
  const fourSided = (s) => ['Top', 'Right', 'Bottom', 'Left'].every((side) => px(s[`border${side}Width`]) >= 0.5 && !/none|hidden/.test(s[`border${side}Style`]) && paint(s[`border${side}Color`])?.a > 0);
  const CONTROL = 'input, select, textarea, button, [role=button], [role=textbox], [role=combobox], [contenteditable=""], [contenteditable=true]';
  const running = () => document.getAnimations().filter((a) => a.playState === 'running');
  const words = (t) => t.trim().split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w));
  const ownText = (el) => [...el.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join(' ').trim();

  const CHECKS = {
    'text.uppercase': ['app deck', () => {
      for (const n of textNodes()) {
        const el = n.parentElement;
        if (machine(el) || !/\p{L}{2}/u.test(n.textContent)) continue;
        const s = getComputedStyle(el);
        if (s.textTransform === 'uppercase' || /small-caps/.test(s.fontVariantCaps)) flag('text.uppercase', el, `text-transform ${s.textTransform}, font-variant-caps ${s.fontVariantCaps}`);
        else if (!theirs(el) && /(?<!\p{L})\p{Lu}{6,}(?!\p{L})/u.test(n.textContent)) flag('text.uppercase', el, 'an all-caps word of 6 or more letters');
      }
    }],
    'less.gradient': ['app deck', () => {
      for (const el of elements()) {
        const s = getComputedStyle(el);
        if (/gradient\(/.test(s.backgroundImage) || /gradient\(/.test(s.borderImageSource)) flag('less.gradient', el, 'gradient in background or border-image');
        for (const paintRef of [s.fill, s.stroke]) {
          const id = /url\("?#([^")]+)"?\)/.exec(paintRef || '')?.[1];
          if (id && /gradient/i.test(document.getElementById(id)?.tagName || '')) flag('less.gradient', el, `SVG paint from #${id}`);
        }
      }
    }],
    'less.glow': ['app deck', () => {
      for (const el of elements()) {
        const s = getComputedStyle(el);
        if (s.textShadow !== 'none' && colours(s.textShadow).some((c) => c.a > 0)) flag('less.glow', el, `text-shadow ${s.textShadow}`);
        else if (colours(s.boxShadow).some(coloured)) flag('less.glow', el, `coloured box-shadow ${s.boxShadow}`);
        else if (/drop-shadow/.test(s.filter) && colours(s.filter).some(coloured)) flag('less.glow', el, `coloured drop-shadow ${s.filter}`);
      }
    }],
    'less.left-border': ['app deck', () => {
      for (const el of elements()) {
        const s = getComputedStyle(el);
        const left = px(s.borderLeftWidth);
        const rest = Math.max(px(s.borderTopWidth), px(s.borderRightWidth), px(s.borderBottomWidth));
        if (left >= 2 && left > rest && !/none|hidden/.test(s.borderLeftStyle) && coloured(paint(s.borderLeftColor))) flag('less.left-border', el, `${left}px coloured left border, other sides ${rest}px`);
      }
    }],
    'less.emoji': ['app deck', () => {
      for (const n of copyNodes()) if (!machine(n.parentElement) && EMOJI.test(n.textContent.replace(new RegExp(SPARKLE, 'gu'), ''))) flag('less.emoji', n.parentElement, 'emoji in text');
    }],
    'less.sparkle': ['app deck', () => {
      for (const el of elements()) if (/sparkle/i.test(iconName(el)) && !(el.parentElement && /sparkle/i.test(iconName(el.parentElement)))) flag('less.sparkle', el, `icon named ${iconName(el).slice(0, 60)}`);
      for (const n of copyNodes()) if (SPARKLE.test(n.textContent)) flag('less.sparkle', n.parentElement, 'sparkle character');
    }],
    'text.key-hint': ['app deck', () => {
      for (const el of elements()) if (el.matches('kbd') && !el.closest('[data-key-list]') && !el.parentElement.closest('kbd')) flag('text.key-hint', el, 'kbd key cap');
      for (const n of copyNodes()) if (!n.parentElement.closest('[data-key-list], kbd') && KEY_TEXT.test(n.textContent)) flag('text.key-hint', n.parentElement, 'shortcut text');
    }],
    'text.button-label': ['app deck', () => {
      for (const el of root.querySelectorAll('button, [role=button], input[type=submit], input[type=button], input[type=reset]')) {
        if (!shown(el)) continue;
        const label = (el.getAttribute('aria-label') || el.value || el.textContent || '').trim().replace(/\s+/g, ' ');
        if (BANNED_LABELS.has(label.toLowerCase())) flag('text.button-label', el, `button labelled "${label}"`);
      }
    }],
    'text.separator': ['app deck', () => {
      for (const n of copyNodes()) {
        const t = n.textContent.trim();
        if (machine(n.parentElement)) continue;
        if (SEPARATORS.includes(t) || /\S\s*[·•∙⋅]\s*\S|\S\s+\|\s+\S/u.test(t)) flag('text.separator', n.parentElement, `separator in "${t.slice(0, 30)}"`);
      }
      for (const el of elements()) {
        if (machine(el)) continue;
        for (const pseudo of ['::before', '::after']) {
          const c = getComputedStyle(el, pseudo).content.replace(/^["']|["']$/g, '').trim();
          if (SEPARATORS.includes(c) || /[·•∙⋅]/u.test(c)) flag('text.separator', el, `${pseudo} content "${c}"`);
        }
      }
    }],
    'text.zero-padded': ['app deck', () => {
      const exempt = (el) => el.closest(`${MACHINE}, time, [data-user-content]`);
      const leadingText = (el) => {
        const walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
        for (let n = walk.nextNode(); n; n = walk.nextNode()) if (n.textContent.trim()) return n;
        return null;
      };
      for (const n of textNodes()) if (!exempt(n.parentElement) && /^0\d{1,2}$/.test(n.textContent.trim())) flag('text.zero-padded', n.parentElement, `"${n.textContent.trim()}"`);
      for (const el of root.querySelectorAll('h1, h2, h3, h4, h5, h6, li, dt, [role=heading], [role=listitem]')) {
        const t = el.textContent.trim();
        const lead = leadingText(el);
        if (shown(el) && !exempt(el) && !(lead && exempt(lead.parentElement)) && /^0\d{1,2}(?=[\s.):-]|$)/.test(t) && ![...el.querySelectorAll('*')].some((c) => flagged.get('text.zero-padded')?.has(c))) flag('text.zero-padded', el, `starts "${t.slice(0, 6)}"`);
      }
    }],
    'type.weight-on-selection': ['app', () => {
      const SELECTED = '[aria-selected=true], [aria-current]:not([aria-current=false]), [data-state=active], [data-state=on], [data-state=checked], [data-state=selected]';
      const weight = (el) => getComputedStyle([el, ...el.querySelectorAll('*')].find((x) => ownText(x)) || el).fontWeight;
      for (const el of root.querySelectorAll(SELECTED)) {
        if (!shown(el) || !el.parentElement) continue;
        const peer = [...el.parentElement.children].find((s) => s !== el && s.tagName === el.tagName && s.getAttribute('role') === el.getAttribute('role') && !s.matches(SELECTED) && shown(s));
        if (peer && weight(peer) !== weight(el)) flag('type.weight-on-selection', el, `weight ${weight(el)} selected, ${weight(peer)} not`);
      }
    }],
    'a11y.contrast': ['app deck', () => {
      for (const n of textNodes()) {
        const el = n.parentElement;
        if (flagged.get('a11y.contrast')?.has(el) || blended(el)) continue;
        const s = getComputedStyle(el);
        const ink = paint(el instanceof SVGElement ? s.fill : s.color);
        const paper = surfaceBehind(el);
        if (!ink || !paper || s.textShadow !== 'none') continue;
        const size = px(s.fontSize);
        const need = size >= 24 || (size >= 18.66 && Number(s.fontWeight) >= 700) ? 3 : 4.5;
        const got = ratio(over(ink, paper), paper);
        if (got < need) flag('a11y.contrast', el, `${got.toFixed(2)} to 1, needs ${need}`);
      }
    }],
    'type.mono-iff-machine': ['app', () => {
      for (const n of textNodes()) {
        const el = n.parentElement;
        const mono = MONO.test(firstFamily(el));
        if (mono && !machine(el)) flag('type.mono-iff-machine', el, `monospace ${firstFamily(el)} outside code, samp, kbd or pre`);
        else if (!mono && machine(el)) flag('type.mono-iff-machine', el, `machine text in ${firstFamily(el)}`);
        else if (!machine(el) && UNWRAPPED_ID.test(n.textContent)) flag('type.mono-iff-machine', el, `unwrapped id ${UNWRAPPED_ID.exec(n.textContent)[0]}`);
      }
    }],
    'less.nested-border': ['app', () => {
      const boxed = elements().filter((el) => el !== document.body && !el.closest(CONTROL) && fourSided(getComputedStyle(el)));
      const set = new Set(boxed);
      for (const el of boxed) {
        for (let p = el.parentElement; p && p !== document.documentElement; p = p.parentElement) {
          if (set.has(p)) { flag('less.nested-border', el, `bordered inside ${nameOf(p)}`); break; }
        }
      }
    }],
    'layout.scrollbar': ['app', () => {
      for (const el of elements()) {
        if (el === document.body) continue;
        const s = getComputedStyle(el);
        const scrolls = (/auto|scroll/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 1) || (/auto|scroll/.test(s.overflowX) && el.scrollWidth > el.clientWidth + 1);
        if (scrolls && !['thin', 'none'].includes(s.scrollbarWidth)) flag('layout.scrollbar', el, `inner scroller with scrollbar-width ${s.scrollbarWidth}`);
      }
    }],
    'motion.idle': ['app deck', () => {
      if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      for (const a of running()) {
        const el = a.effect?.target;
        if (el && root.contains(el) && a.effect.getComputedTiming().iterations === Infinity && !el.closest('[data-live]')) flag('motion.idle', el, `${a.animationName || a.constructor.name} runs forever after settle`);
      }
    }],
    'motion.reduced': ['app deck', () => {
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      for (const a of running()) {
        const el = a.effect?.target;
        if (el && root.contains(el)) flag('motion.reduced', el, `${a.animationName || a.constructor.name} runs with reduced motion asked for`);
      }
    }],
    'layout.overflow': ['app', () => {
      const doc = document.documentElement;
      if (doc.scrollWidth > doc.clientWidth + 1) {
        const wide = elements().filter((el) => el.getBoundingClientRect().right > doc.clientWidth + 1);
        flag('layout.overflow', wide[wide.length - 1] || doc, `page is ${doc.scrollWidth}px wide in a ${doc.clientWidth}px viewport`);
      }
    }],
    'text.no-person': ['app deck', () => {
      const people = (opts.people || []).filter(Boolean);
      if (!people.length) return;
      const hit = new RegExp(`\\b(${people.map((p) => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|')})\\b`, 'i');
      for (const n of textNodes()) if (hit.test(n.textContent)) flag('text.no-person', n.parentElement, `names ${hit.exec(n.textContent)[1]}`);
    }],
  };

  const plugged = plugins.map((p) => p({
    root, opts, flag, flagged, shown, machine, elements, textNodes, copyNodes, paint, coloured, colours, px, ownText, words, iconName, nameOf, sourceOf,
    chroma, hue, ratio, over, backdrop, surfaceBehind, fourSided, SHAPES, MACHINE, CONTROL,
  }));
  plugged.forEach((p) => Object.assign(CHECKS, p.checks));
  const slideNote = () => plugged.find((p) => p.note)?.note() ?? '';
  const declared = Object.entries(CHECKS).filter(([, [p]]) => p.split(' ').includes(profile)).map(([id]) => id);
  if (opts.list) return { profile, checks: declared };
  if (!root) return { error: profile === 'deck' ? `no slide ${(opts.slideIndex ?? 0) + 1}; mark slides as section.slide or [data-slide]` : 'no body', slides: slides.length };
  if (profile === 'deck' && opts.slideIndex !== undefined && root.getClientRects().length === 0) return { error: `slide ${opts.slideIndex + 1} is not shown at #${opts.slideIndex + 1}; show slide n when the URL hash is #n` };
  for (const id of declared) if (!only || only.has(id)) CHECKS[id][1]();
  const strings = [...new Set(copyNodes().filter((n) => !machine(n.parentElement)).map((n) => n.textContent.trim().replace(/\s+/g, ' ')))];
  const head = profile === 'deck' ? root.querySelector('h1, h2') : null;
  return {
    profile,
    url: location.href,
    viewport: { width: innerWidth, height: innerHeight },
    checks: declared,
    findings,
    strings,
    ...(profile === 'deck' ? { slides: slides.length, slide: (opts.slideIndex ?? 0) + 1, note: slideNote(), titleColour: head ? getComputedStyle(head).color : null } : {}),
  };
})
