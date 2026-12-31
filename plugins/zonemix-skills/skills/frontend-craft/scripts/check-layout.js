// Layout and behaviour checks of the runtime audit: check-ui.js calls it with its helpers, as `(${core})(opts, ${layout}, ...)`.
(({ root, flag, shown, px, paint, ratio, over, backdrop, nameOf }) => {
  const COLLECTION = 'ul, ol, table, [role=list], [role=grid], [role=table], [role=feed]';
  const NOT_COLLECTION = 'nav, [role=navigation], [role=menu], [role=menubar], [role=listbox], [role=tablist]';
  const ROWS = 'li, tr, [role=row], [role=listitem], [role=article]';
  const CLICKABLE = 'a[href], button, [role=link], [role=button]';
  const BUTTONISH = 'button, [role=button], input[type=submit], input[type=button], input[type=reset], a[href]';
  const SIZED = 'button, [role=button], select, input:not([type=checkbox]):not([type=radio]):not([type=hidden]):not([type=range]):not([type=color])';
  const TEXT = 'p, li, h1, h2, h3, h4, h5, h6, label, figcaption, dt, dd, blockquote';
  const MORE = /^(?:show|load|see|view)\s+(?:more|all)\b|^more\b|^next\b/i;
  const rowsOf = (list) => [...list.querySelectorAll(ROWS)].filter((r) => r.closest(COLLECTION) === list && !r.closest('thead') && shown(r));
  const collections = (within) => [...within.querySelectorAll(COLLECTION)].filter((c) => shown(c) && !c.closest(NOT_COLLECTION) && !c.parentElement.closest(COLLECTION));
  const docBottom = (el) => el.getBoundingClientRect().bottom + scrollY;
  const filled = (el) => {
    const bg = paint(getComputedStyle(el).backgroundColor);
    if (!bg || bg.a <= 0.5) return false;
    const under = backdrop(el.parentElement);
    return ratio(over(bg, under), under) >= 3;
  };
  const hits = (row, link) => {
    const r = row.getBoundingClientRect();
    const points = [[r.left + r.width / 2, r.top + r.height / 2], [r.left + 4, r.top + 4], [r.right - 4, r.top + 4], [r.left + 4, r.bottom - 4], [r.right - 4, r.bottom - 4]];
    return points.filter(([x, y]) => {
      const hit = document.elementFromPoint(x, y);
      return !(hit && (hit === link || link.contains(hit) || (row.contains(hit) && getComputedStyle(hit).cursor === 'pointer')));
    }).length;
  };
  const cue = (row, link) => {
    const r = row.getBoundingClientRect();
    if ([...row.querySelectorAll('[data-row-cue]')].some(shown)) return true;
    if ([...row.querySelectorAll('svg, img')].some((i) => shown(i) && i.getBoundingClientRect().left >= r.left + 0.8 * r.width)) return true;
    return /underline/.test(getComputedStyle(link).textDecorationLine);
  };

  const checks = {
    'layout.fold': ['app', () => {
      const main = document.querySelector('main, [role=main]');
      if (!main || !shown(main)) return;
      const h1 = main.querySelector('h1');
      if (h1 && shown(h1) && docBottom(h1) > innerHeight) flag('layout.fold', h1, `h1 ends at ${Math.round(docBottom(h1))} px, below the ${innerHeight} px fold`);
      const first = collections(main)[0];
      const item = first && rowsOf(first)[0];
      if (item && docBottom(item) > innerHeight) flag('layout.fold', item, `first item ends at ${Math.round(docBottom(item))} px, below the ${innerHeight} px fold`);
    }],
    'layout.sibling-size': ['app', () => {
      const parents = new Set([...root.querySelectorAll(SIZED)].filter(shown).map((c) => c.parentElement));
      for (const parent of parents) {
        const kids = [...parent.children].filter((c) => c.matches(SIZED) && shown(c));
        for (let i = 1; i < kids.length; i += 1) {
          const a = kids[i - 1].getBoundingClientRect();
          const b = kids[i].getBoundingClientRect();
          const side = a.top < b.bottom && b.top < a.bottom;
          if (side && Math.abs(a.height - b.height) > 1) flag('layout.sibling-size', kids[i], `${Math.round(b.height)} px tall beside ${nameOf(kids[i - 1])} at ${Math.round(a.height)} px`);
        }
      }
    }],
    'layout.container-width': ['app', () => {
      for (const el of root.querySelectorAll(TEXT)) {
        if (!shown(el) || el.closest('form, dialog, [role=dialog]')) continue;
        const s = getComputedStyle(el);
        if (s.maxWidth === 'none' || !el.parentElement) continue;
        const ps = getComputedStyle(el.parentElement);
        const room = el.parentElement.clientWidth - px(ps.paddingLeft) - px(ps.paddingRight);
        const cap = s.maxWidth.endsWith('%') ? (px(s.maxWidth) / 100) * room : px(s.maxWidth);
        const width = el.getBoundingClientRect().width;
        if (width < room - 1 && Math.abs(width - cap) <= 1) flag('layout.container-width', el, `max-width ${s.maxWidth} holds the text to ${Math.round(width)} of ${Math.round(room)} px`);
      }
    }],
    'behavior.show-more': ['app', () => {
      for (const list of collections(root)) {
        const n = rowsOf(list).length;
        if (n <= 25) continue;
        const near = [list, list.nextElementSibling, list.nextElementSibling?.nextElementSibling].filter(Boolean);
        const capped = near.some((el) => [...el.querySelectorAll('button, a[href], [role=button]'), el].some((c) => c.matches('button, a[href], [role=button]') && MORE.test(c.textContent.trim()))
          || el.matches('nav[aria-label*=pagination i]') || el.querySelector('nav[aria-label*=pagination i]'));
        if (!capped) flag('behavior.show-more', list, `${n} items with no Show more or pagination`);
      }
    }],
    'behavior.row-click': ['app', () => {
      for (const row of root.querySelectorAll(ROWS)) {
        if (!shown(row) || row.closest(`${NOT_COLLECTION}, thead`)) continue;
        const links = [...row.querySelectorAll(CLICKABLE)].filter(shown);
        if (links.length !== 1) continue;
        const r = row.getBoundingClientRect();
        if (r.top < 0 || r.bottom > innerHeight) continue;
        const missed = hits(row, links[0]);
        if (missed) flag('behavior.row-click', row, `${missed} of 5 points in the row miss its link`);
        else if (!cue(row, links[0])) flag('behavior.row-click', row, 'no cue shows at rest');
      }
    }],
    'behavior.one-primary': ['app', () => {
      const views = new Map();
      for (const el of root.querySelectorAll(BUTTONISH)) {
        if (!shown(el) || !filled(el)) continue;
        const view = el.closest('dialog[open], [aria-modal=true]') || root;
        if (!views.has(view)) views.set(view, []);
        views.get(view).push(el);
      }
      for (const [, list] of views) for (const el of list.slice(1)) flag('behavior.one-primary', el, `filled button ${list.indexOf(el) + 1} of ${list.length} in the view; the first is ${nameOf(list[0])} "${list[0].textContent.trim().slice(0, 20)}"`);
    }],
    'behavior.no-nested-modals': ['app', () => {
      const modals = [...document.querySelectorAll('dialog, [aria-modal=true]')].filter((d) => shown(d) && (d.matches('[aria-modal=true]') || d.matches(':modal')));
      for (const d of modals.slice(1)) flag('behavior.no-nested-modals', d, `${modals.length} modals open at once`);
    }],
  };
  return { checks };
})
