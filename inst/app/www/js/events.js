/* WorldWrapped Events lab (plugs into worldwrapped.js through window.WWModules).
 * Pick an event (curated, spotted in the news desk's coverage, or your own), run the experiment of
 * engine.js on the country-day panel, and read the answer: a verdict, the eight measures, the days
 * around the event, one dot per country, the songs that rose, and the news. Your events live in this
 * browser (localStorage) and travel in share links and CSV files.
 * Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to re-parse. */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var W, E, L = {
    data: null, panel: null, panelP: null, source: 'curated', cat: 'all', query: '', selected: null,
    baseline: 28, metric: null, mine: [], result: null, seq: 0
  };
  var STORE = 'ww-events-mine';

  // ------------------------------------------------------------------ data
  function normalise(ev) {
    var rows = W.rows;
    ev.catalogue = rows(ev.catalogue);
    ev.tracks = rows(ev.tracks);
    ev.trackBy = {};
    ev.tracks.forEach(function (t) { ev.trackBy[t.id] = t; });
    ev.byId = {};
    ev.catalogue.forEach(function (e) { ev.byId[e.id] = e; });
    Object.keys(ev.songs || {}).forEach(function (k) { ev.songs[k] = rows(ev.songs[k]); });
    Object.keys(ev.headlines || {}).forEach(function (k) { ev.headlines[k] = rows(ev.headlines[k]); });
    return ev;
  }
  function regionOf() {
    var out = {};
    W.App.meta.markets.forEach(function (m) { out[m.code] = m.region; });
    return out;
  }
  function loadPanel() {
    return W.panel().then(function (p) { L.panel = p; return p; });
  }
  function loadMine() {
    try { L.mine = JSON.parse(localStorage.getItem(STORE) || '[]').filter(valid); } catch (e) { L.mine = []; }
  }
  function saveMine() { try { localStorage.setItem(STORE, JSON.stringify(L.mine)); } catch (e) { /* blocked */ } }
  function valid(e) { return e && e.name && /^\d{4}-\d\d-\d\d$/.test(e.start) && /^\d{4}-\d\d-\d\d$/.test(e.end) && e.end >= e.start; }
  function all() { return L.data.catalogue.concat(L.mine); }
  function find(id) { return L.data.byId[id] || L.mine.filter(function (e) { return e.id === id; })[0]; }
  function colourOf(cat) { return (L.data.colours || {})[cat] || 'var(--ww-neutral)'; }
  function metricMeta(key) { return W.rows(L.data.metrics).filter(function (m) { return m.key === key; })[0] || { key: key, label: key, up: 'higher', down: 'lower' }; }

  // ------------------------------------------------------------------ words
  function placesOf(ev) {
    var ms = E.marketsFor(ev.places, W.App.meta.markets.filter(function (m) { return m.code !== 'GLOBAL'; }).map(function (m) { return m.code; }), regionOf());
    var worldwide = /(^|\s)ALL(\s|$)/i.test(ev.places || '') || !String(ev.places || '').trim();
    return { codes: ms, worldwide: worldwide };
  }
  function placesText(ev, short) {
    var p = placesOf(ev);
    if (p.worldwide) return 'Worldwide';
    var names = p.codes.map(W.marketName);
    if (short && names.length > 3) return names.slice(0, 2).join(', ') + ' +' + (names.length - 2);
    return names.join(', ');
  }
  function whose(ev) {
    var p = placesOf(ev);
    if (p.worldwide) return 'The world\u2019s charts';
    if (p.codes.length === 1) { var nm = W.marketName(p.codes[0]); return nm + (/s$/.test(nm) ? '\u2019' : '\u2019s') + ' charts'; }
    if (p.codes.length <= 3) return 'The charts of ' + p.codes.map(W.marketName).join(' and ');
    return 'The charts of ' + p.codes.length + ' countries';
  }
  function moved(key, effect) {
    var m = metricMeta(key);
    if (key === 'debuts') return effect > 0 ? 'took in more new songs' : 'took in fewer new songs';
    return 'got ' + (effect > 0 ? m.up : m.down);
  }
  function delta(key, v) {
    if (!W.num(v)) return '\u2013';
    var sign = v > 0 ? '+' : '\u2212';
    return key === 'tempo' ? sign + Math.abs(v).toFixed(1) + ' BPM' : sign + Math.abs(v * 100).toFixed(1) + ' pts';
  }
  function sentence(t) { t = String(t || '').trim(); return !t || /[.!?]$/.test(t) ? t : t + '.'; }
  function level(key, v) { return !W.num(v) ? '\u2013' : key === 'tempo' ? v.toFixed(1) + ' BPM' : (100 * v).toFixed(1) + '%'; }
  function dateRange(ev) {
    var days = Math.round((W.parseDate(ev.end) - W.parseDate(ev.start)) / 864e5) + 1;
    return (ev.start === ev.end ? W.fmtDate(ev.start) : W.fmtDate(ev.start) + ' \u2013 ' + W.fmtDate(ev.end)) + ' \u00b7 ' + W.plural(days, 'day');
  }
  function badge(verdict, key, effect) {
    if (verdict === 'clear' || verdict === 'weak') {
      return '<span class="ww-ev-badge is-' + verdict + '">' + W.esc(metricMeta(key).label) + ' ' + (effect > 0 ? '\u2191' : '\u2193') + '</span>';
    }
    return '<span class="ww-ev-badge">no clear change</span>';
  }

  // ------------------------------------------------------------------ the list
  function inPeriod(ev) {                  // the period pill filters the list (years overlap)
    var y = W.App.period;
    return !y || y === 'all' || (ev.end >= y + '-01-01' && ev.start <= y + '-12-31');
  }
  function listed() {
    var q = L.query.toLowerCase();
    return (L.source === 'mine' ? L.mine : L.data.catalogue.filter(function (e) { return L.source === 'news' ? e.source !== 'Curated' : e.source === 'Curated'; }))
      .filter(inPeriod)
      .filter(function (e) { return L.cat === 'all' || e.category === L.cat; })
      .filter(function (e) { return !q || (e.name + ' ' + (e.description || '') + ' ' + placesText(e)).toLowerCase().indexOf(q) >= 0; });
  }
  function renderList() {
    var box = W.$('[data-ev-list]', W.App.root), cats = W.$('[data-ev-cats]', W.App.root);
    if (!box) return;
    var base = (L.source === 'mine' ? L.mine : L.data.catalogue.filter(function (e) { return L.source === 'news' ? e.source !== 'Curated' : e.source === 'Curated'; })).filter(inPeriod);
    var present = {};
    base.forEach(function (e) { present[e.category] = (present[e.category] || 0) + 1; });
    if (L.cat !== 'all' && !present[L.cat]) L.cat = 'all';
    cats.innerHTML = '<button type="button" class="ww-chip is-sm" aria-pressed="' + (L.cat === 'all') + '" data-ev-cat="all">All \u00b7 ' + base.length + '</button>' +
      Object.keys(present).sort().map(function (c) {
        return '<button type="button" class="ww-chip is-sm" aria-pressed="' + (L.cat === c) + '" data-ev-cat="' + W.esc(c) + '"><i class="ww-ev-dot" style="--c:' + colourOf(c) + '"></i>' + W.esc(c) + ' \u00b7 ' + present[c] + '</button>';
      }).join('');
    var list = listed();
    var period = W.P().period.id;
    box.innerHTML = list.length ? list.map(function (e) {
      var h = L.data.byId[e.id] ? { verdict: e.verdict, metric: e.metric, effect: e.effect } : e._head || null;
      return '<button type="button" class="ww-ev-row" role="option" aria-selected="' + (L.selected === e.id) + '" data-ev="' + W.esc(e.id) + '">' +
        '<i class="ww-ev-dot" style="--c:' + colourOf(e.category) + '" title="' + W.esc(e.category) + '"></i>' +
        '<span class="ww-ev-main"><b>' + W.esc(e.name) + '</b><span>' + W.esc(W.fmtDate(e.start)) + ' \u00b7 ' + W.esc(placesText(e, true)) + '</span></span>' +
        (h ? badge(h.verdict, h.metric, h.effect) : '<span class="ww-ev-badge">yours</span>') + '</button>';
    }).join('') : '<p class="ww-empty">' + (L.source === 'mine' ? 'No events of yours yet. Create one with \u201cNew event\u201d, or import a CSV file.' :
      'No event matches' + (period !== 'all' ? ' in ' + period + ' (the period pill filters the list)' : '') + '.') + '</p>';
  }

  // ------------------------------------------------------------------ the experiment
  function select(id, opts) {
    var ev = find(id);
    if (!ev) return;
    L.selected = id;
    L.metric = null;
    W.$$('.ww-ev-row', W.App.root).forEach(function (r) { r.setAttribute('aria-selected', r.getAttribute('data-ev') === id ? 'true' : 'false'); });
    W.App.hash.ev = ev.source === 'Yours' ? 'my:' + packEvent(ev) : ev.id;
    if (!(opts && opts.silent)) W.writeHash();
    run();
  }
  function run() {
    var ev = find(L.selected), box = W.$('[data-ev-result]', W.App.root);
    if (!ev || !box) return;
    var ticket = ++L.seq;
    box.classList.add('is-loading');
    loadPanel().then(function (panel) {
      if (ticket !== L.seq) return;
      var res;
      try {
        res = E.effect(panel, ev.start, ev.end, ev.places, { baseline: L.baseline, regionOf: regionOf() });
      } catch (err) {
        box.classList.remove('is-loading');
        box.innerHTML = header(ev) + '<div class="ww-card"><p class="ww-empty">' + W.esc(err.message) + '.</p></div>';
        return;
      }
      L.result = res;
      var h = E.headline(res);
      if (!L.metric) L.metric = h.metric;
      if (ev.source === 'Yours') { ev._head = { verdict: h.verdict, metric: h.metric, effect: h.effect }; }
      box.classList.remove('is-loading');
      box.innerHTML = header(ev) + verdictHtml(ev, res, h) +
        '<div class="ww-ev-stack">' +
        '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">Eight measures, against ordinary windows</p><h3 class="ww-card-title">The fingerprint</h3></div></div>' +
        '<div class="ww-ev-fp" role="radiogroup" aria-label="Measure to plot" data-ev-fp></div><p class="ww-note">Bars are z-scores: the change divided by the spread of the placebo windows; the shaded band is \u00b12. The p of each measure is unadjusted: with eight measures, one of them often looks unusual by chance, which is why the verdict uses the adjusted test. Pick a measure to plot it.</p></article>' +
        '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">Day by day</p><h3 class="ww-card-title" data-ev-chart-title></h3></div></div>' +
        '<div class="ww-chart is-ev" data-ev-chart role="img"></div><div class="ww-legend is-inline" data-ev-legend></div></article>' +
        '</div>' +
        '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">Change during the event, one dot per country</p><h3 class="ww-card-title" data-ev-dots-title></h3></div></div>' +
        '<div class="ww-ev-dots" data-ev-dots></div><div class="ww-legend is-inline"><span><i style="--c:var(--ww-accent)"></i>Affected countries</span><span><i style="--c:var(--ww-fill-2)"></i>Other countries</span></div></article>' +
        '<div class="ww-ev-grid">' +
        '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">Chart points per country-day, event vs before</p><h3 class="ww-card-title">Songs that rose</h3></div></div><div data-ev-songs></div></article>' +
        '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">In the affected countries, during the event</p><h3 class="ww-card-title">At #1</h3></div></div><div data-ev-ones></div></article>' +
        '</div>' + newsHtml(ev);
      renderFingerprint();
      renderChart();
      renderDots();
      renderSongs(ev, res);
      renderOnes(res);
      if (ev.source === 'Yours') renderList();
    }, function (err) {
      box.classList.remove('is-loading');
      box.innerHTML = '<p class="ww-empty">The events data could not be loaded (' + W.esc(err && err.message) + ').</p>';
    });
  }

  function header(ev) {
    return '<article class="ww-card ww-ev-head">' +
      '<p class="ww-label"><i class="ww-ev-dot" style="--c:' + colourOf(ev.category) + '"></i>' + W.esc(ev.category) + ' \u00b7 ' + W.esc(ev.source) + '</p>' +
      '<h3 class="ww-ev-title">' + W.esc(ev.name) + '</h3>' +
      '<p class="ww-ev-meta">' + W.esc(dateRange(ev)) + ' \u00b7 ' + W.esc(placesText(ev)) + '</p>' +
      (ev.description || ev.reference ? '<p class="ww-ev-desc">' + W.esc(sentence(ev.description)) + (ev.reference ? ' <span class="ww-soft">Reference: ' + W.esc(ev.reference) + '.</span>' : '') + '</p>' : '') +
      '<div class="ww-ev-controls"><span>Compared with the</span>' +
      '<div class="ww-seg is-sm" role="radiogroup" aria-label="Baseline" data-seg="evbase">' + [14, 28, 56].map(function (b) {
        return '<button type="button" role="radio" aria-checked="' + (L.baseline === b) + '" tabindex="' + (L.baseline === b ? 0 : -1) + '" data-value="' + b + '">' + (b / 7) + ' weeks</button>';
      }).join('') + '</div><span>before</span>' +
      '<span class="ww-ev-btns"><button type="button" class="ww-btn is-ghost is-sm" data-action="ev-edit">' + (ev.source === 'Yours' ? 'Edit' : 'Edit as my event') + '</button>' +
      (ev.source === 'Yours' ? '<button type="button" class="ww-btn is-plain is-sm" data-action="ev-delete">Delete</button>' : '') +
      '<button type="button" class="ww-btn is-plain is-sm" data-action="share">Share</button></span></div></article>';
  }

  function holidayInBaseline(ev, res) {
    var p = placesOf(ev), bs = E.isoDay(L.panel, res.s - res.baseline), be = E.isoDay(L.panel, res.s - 1);
    return L.data.catalogue.filter(function (h) {
      if (h.category !== 'Holiday & culture' && h.category !== 'Religion') return false;
      if (h.id === ev.id || h.end < bs || h.start > be) return false;
      var hp = placesOf(h);
      return hp.worldwide || p.worldwide || hp.codes.some(function (c) { return p.codes.indexOf(c) >= 0; });
    }).map(function (h) { return h.name; });
  }

  function verdictHtml(ev, res, h) {
    var m = metricMeta(h.metric), r = res.metrics[h.metric], fam = res.family;
    var k = W.num(fam.p) ? Math.max(0, Math.round(fam.p * (fam.n + 1) - 1)) : null;
    var neutral = h.verdict === 'none', who = whose(ev), lower = who.indexOf('The ') === 0 ? 'the ' + who.slice(4) : who;
    var big = h.verdict === 'clear' ? who + ' ' + moved(h.metric, h.effect) + '.' :
      h.verdict === 'weak' ? 'A weak signal: ' + lower + ' ' + moved(h.metric, h.effect) + '.' :
      'No clear change: ' + lower + ' sounded as usual.';
    var sub = m.label + ': ' + level(h.metric, r.treated_before) + ' before, ' + level(h.metric, r.treated_during) + ' during' +
      (res.control.length ? ' (' + delta(h.metric, h.effect) + ' beyond the change in the other ' + res.control.length + ' countries).' : ' (' + delta(h.metric, h.effect) + ').');
    var stat = k === null ? '' : neutral ?
      k + ' of the ' + fam.n + ' ordinary windows moved as much on their strongest measure (p = ' + fam.p.toFixed(3) + ', adjusted for eight measures).' :
      'On its strongest measure, ' + (k === 0 ? 'none of the ' + fam.n : 'only ' + k + ' of ' + fam.n) +
      ' ordinary windows moved as much (p = ' + fam.p.toFixed(3) + ', adjusted for eight measures).';
    var notes = [];
    if (!res.control.length) notes.push('Worldwide event: there are no other countries to compare with, so anything seasonal is part of the change.');
    var hol = holidayInBaseline(ev, res);
    if (hol.length) notes.push('Heads-up: the baseline includes ' + hol.slice(0, 2).join(' and ') + ', which can create a change on its own. Try another baseline length.');
    notes.push('A coincidence in time is not proof of cause.');
    return '<div class="ww-verdict-box ww-ev-verdict' + (neutral ? ' is-neutral' : '') + (h.verdict === 'weak' ? ' is-weak' : '') + '">' +
      '<p class="ww-verdict-vs"><b>' + W.esc(h.verdict === 'clear' ? 'Clear change' : h.verdict === 'weak' ? 'Weak signal' : 'No clear change') + '</b> \u00b7 ' + W.esc(placesText(ev, true)) + ' vs ' + (res.control.length ? 'the other countries' : 'the weeks before') + '</p>' +
      '<p class="ww-verdict-big">' + W.esc(big) + '</p>' +
      '<p class="ww-ev-sub">' + W.esc(sub) + ' ' + W.esc(stat) + '</p>' +
      '<p class="ww-note">' + W.esc(notes.join(' ')) + '</p></div>';
  }

  function renderFingerprint() {
    var box = W.$('[data-ev-fp]', W.App.root), res = L.result;
    if (!box || !res) return;
    box.innerHTML = W.rows(L.data.metrics).map(function (m) {
      var r = res.metrics[m.key], z = r.z, w = W.num(z) ? Math.min(Math.abs(z), 4) / 4 * 50 : 0;
      var on = L.metric === m.key;
      return '<button type="button" class="ww-fp-row" role="radio" aria-checked="' + on + '" data-ev-metric="' + m.key + '">' +
        '<span>' + W.esc(m.label) + '</span>' +
        '<span class="ww-fp-track"><i style="left:' + (W.num(z) && z < 0 ? 50 - w : 50).toFixed(1) + '%;width:' + w.toFixed(1) + '%" class="' + (W.num(z) && Math.abs(z) >= 2 ? 'is-strong' : '') + '"></i></span>' +
        '<b>' + delta(m.key, r.effect) + '</b><small>' + (W.num(r.p) ? 'p ' + r.p.toFixed(2) : '') + '</small></button>';
    }).join('');
  }

  function renderChart() {
    var box = W.$('[data-ev-chart]', W.App.root), res = L.result;
    if (!box || !res) return;
    var sz = W.sizeOf(box, renderChart);
    if (!sz) return;
    var key = L.metric, m = metricMeta(key), r = res.metrics[key];
    W.$('[data-ev-chart-title]', W.App.root).textContent = m.label + (key === 'tempo' ? ' (BPM)' : '');
    var Wd = sz.w, H = sz.h, Lm = 46, Rm = 12, T = 14, B = 28;
    var from = res.from, to = res.to, xs = function (i) { return Lm + (i - from) / Math.max(1, to - from) * (Wd - Lm - Rm); };
    var ser = [r.series_treated].concat(res.control.length ? [r.series_control] : []);
    var lo = Infinity, hi = -Infinity;
    ser.forEach(function (g) { for (var i = from; i <= to; i++) { var v = g[i - 1]; if (v === v) { lo = Math.min(lo, v); hi = Math.max(hi, v); } } });
    if (!isFinite(lo)) { box.innerHTML = '<p class="ww-empty">No data in this window.</p>'; return; }
    var pad = (hi - lo) * 0.12 || (key === 'tempo' ? 1 : 0.01); lo -= pad; hi += pad;
    var ys = function (v) { return T + (1 - (v - lo) / (hi - lo)) * (H - T - B); };
    var fmt = function (v) { return key === 'tempo' ? v.toFixed(0) : (100 * v).toFixed(0) + '%'; };
    var svg = '<svg viewBox="0 0 ' + Wd + ' ' + H + '" aria-hidden="true">';
    svg += '<rect x="' + xs(res.s - res.baseline).toFixed(1) + '" y="' + T + '" width="' + (xs(res.s - 1) - xs(res.s - res.baseline)).toFixed(1) + '" height="' + (H - T - B) + '" style="fill:var(--ww-fill)"/>';
    svg += '<rect x="' + xs(res.s - 0.5).toFixed(1) + '" y="' + T + '" width="' + Math.max(3, xs(res.e + 0.5) - xs(res.s - 0.5)).toFixed(1) + '" height="' + (H - T - B) + '" style="fill:var(--ww-accent-soft)"/>';
    svg += '<g class="ww-grid">';
    for (var g = 0; g <= 3; g++) { var v = lo + (hi - lo) * g / 3; svg += '<line x1="' + Lm + '" x2="' + (Wd - Rm) + '" y1="' + ys(v).toFixed(1) + '" y2="' + ys(v).toFixed(1) + '"/><text x="' + (Lm - 6) + '" y="' + (ys(v) + 4).toFixed(1) + '" text-anchor="end">' + fmt(v) + '</text>'; }
    svg += '<text x="' + ((xs(res.s - res.baseline) + xs(res.s - 1)) / 2).toFixed(1) + '" y="' + (H - 8) + '" text-anchor="middle">baseline</text>';
    svg += '<text x="' + ((xs(res.s) + xs(res.e)) / 2).toFixed(1) + '" y="' + (H - 8) + '" text-anchor="middle" style="fill:var(--ww-accent);font-weight:600">event</text></g>';
    var path = function (gs) {
      var d = '', pen = false;
      for (var i = from; i <= to; i++) { var v = gs[i - 1]; if (v === v) { d += (pen ? 'L' : 'M') + xs(i).toFixed(1) + ',' + ys(v).toFixed(1); pen = true; } else pen = false; }
      return d;
    };
    if (res.control.length) svg += '<path class="ww-line" d="' + path(r.series_control) + '" style="stroke:var(--ww-compare)"/>';
    svg += '<path class="ww-line" d="' + path(r.series_treated) + '" style="stroke:var(--ww-accent);stroke-width:2.4"/></svg>';
    box.innerHTML = svg;
    var ev = find(L.selected);
    W.$('[data-ev-legend]', W.App.root).innerHTML = '<span><i style="--c:var(--ww-accent)"></i>' + W.esc(placesText(ev, true)) + (res.treated.length > 1 ? ' (average of ' + res.treated.length + ' countries)' : '') + '</span>' +
      (res.control.length ? '<span><i style="--c:var(--ww-compare)"></i>The other ' + res.control.length + ' countries</span>' : '');
    box.onmousemove = function (e) {
      var rc = box.getBoundingClientRect(), px = (e.clientX - rc.left) * (Wd / rc.width);
      var i = Math.round(from + (px - Lm) / (Wd - Lm - Rm) * (to - from));
      if (i < from || i > to) { W.Tip.hide(); return; }
      var a = r.series_treated[i - 1], b = res.control.length ? r.series_control[i - 1] : NaN;
      W.Tip.show('<b>' + W.esc(W.fmtDate(E.isoDay(L.panel, i), true)) + '</b><div class="ww-tip-row"><span>Affected</span><b style="display:inline">' + (a === a ? level(key, a) : '\u2013') + '</b></div>' +
        (res.control.length ? '<div class="ww-tip-row"><span>Others</span><b style="display:inline">' + (b === b ? level(key, b) : '\u2013') + '</b></div>' : ''), e.clientX, e.clientY);
    };
    box.onmouseleave = W.Tip.hide;
  }

  function renderDots() {
    var box = W.$('[data-ev-dots]', W.App.root), res = L.result;
    if (!box || !res) return;
    var sz = W.sizeOf(box, renderDots);
    if (!sz) return;
    var key = L.metric, m = metricMeta(key), codes = L.panel.codes;
    W.$('[data-ev-dots-title]', W.App.root).textContent = m.label + ': during vs before';
    var pts = codes.map(function (c, i) { return { code: c, v: res.metrics[key].per_market[i], on: res.treated.indexOf(c) >= 0 }; }).filter(function (d) { return d.v === d.v; });
    if (!pts.length) { box.innerHTML = '<p class="ww-empty">No data.</p>'; return; }
    var ext = Math.max.apply(null, pts.map(function (d) { return Math.abs(d.v); })) || 0.01;
    var size = 22, bw = size * 1.08, nb = Math.max(3, Math.floor(sz.w / bw)), H = sz.h, base = H - 28 - size / 2;
    var bins = {};
    pts.sort(function (a, b) { return a.on - b.on; }).forEach(function (d) {
      var b = Math.min(nb - 1, Math.max(0, Math.floor((d.v + ext) / (2 * ext) * nb)));
      (bins[b] = bins[b] || []).push(d);
    });
    var tallest = Math.max.apply(null, Object.keys(bins).map(function (k) { return bins[k].length; }));
    var step = Math.min(bw, (base - size / 2) / Math.max(1, tallest - 1));
    var html = '';
    Object.keys(bins).forEach(function (b) {
      bins[b].forEach(function (d, j) {
        var x = (+b + 0.5) * (sz.w / nb), y = base - j * step;
        html += '<span class="ww-evdot' + (d.on ? ' is-on' : '') + '" style="left:' + x.toFixed(1) + 'px;top:' + y.toFixed(1) + 'px" title="' +
          W.esc(W.marketName(d.code) + ': ' + delta(key, d.v)) + '">' + (d.on ? d.code : '') + '</span>';
      });
    });
    var zero = sz.w / 2;
    html += '<span class="ww-evdots-axis"><i style="left:' + zero + 'px"></i><em style="left:0">' + W.esc(delta(key, -ext)) + ' \u00b7 ' + W.esc(metricMeta(key).down) + '</em>' +
      '<em style="left:' + zero + 'px;transform:translateX(-50%)">no change</em><em style="right:0">' + W.esc(metricMeta(key).up) + ' \u00b7 ' + W.esc(delta(key, ext)) + '</em></span>';
    box.innerHTML = html;
  }

  function songRow(t, i, val) {
    var sid = t.sid || (L.data.trackBy[t.id] || {}).sid;
    return W.trackRow({ id: t.id, name: t.name, artists: t.artists, cover: t.cover, sid: sid }, i + 1, val, null, true);
  }
  function renderSongs(ev, res) {
    var box = W.$('[data-ev-songs]', W.App.root);
    if (!box) return;
    var show = function (list, note) {
      list = W.rows(list);
      box.innerHTML = (list.length ? '<div class="ww-rows is-compact">' + list.map(function (s, i) {
        var t = L.data.trackBy[s.id] || s;
        return songRow({ id: s.id, name: t.name || s.name, artists: t.artists || s.artists, cover: t.cover != null ? t.cover : s.cover }, i,
          '+' + s.gain.toFixed(1) + '<small>' + s.before.toFixed(1) + ' \u2192 ' + s.during.toFixed(1) + '</small>');
      }).join('') + '</div>' : '<p class="ww-empty">No song gained chart points.</p>') + (note ? '<p class="ww-note">' + W.esc(note) + '</p>' : '');
    };
    if (W.App.mode === 'shiny') {
      box.innerHTML = '<p class="ww-empty">Asking the server\u2026</p>';
      W.request('songs', { start: ev.start, end: ev.end, places: ev.places || 'ALL', baseline: L.baseline }).then(function (r) { show(r, ''); },
        function (e) { box.innerHTML = '<p class="ww-empty">' + W.esc(e.message) + '</p>'; });
    } else if (L.data.songs[ev.id]) {
      show(L.data.songs[ev.id], L.baseline !== 28 ? 'Compared with the 28 days before (precomputed for this file).' : '');
    } else {
      box.innerHTML = '<p class="ww-empty">This file lists the songs that rose for the catalogue\u2019s events. For your own events, the Shiny app computes them on the server; the #1 songs are on the right.</p>';
    }
  }
  function renderOnes(res) {
    var box = W.$('[data-ev-ones]', W.App.root);
    if (!box) return;
    var list = E.numberOnes(L.panel, res, 6);
    box.innerHTML = list.length ? '<div class="ww-rows is-compact">' + list.map(function (s, i) {
      var t = L.data.trackBy[s.id] || { name: '#' + s.id, artists: '' };
      return songRow({ id: s.id, name: t.name, artists: t.artists, cover: t.cover }, i, s.days + '<small>country-days</small>');
    }).join('') + '</div>' : '<p class="ww-empty">No chart data for these days.</p>';
  }
  function newsHtml(ev) {
    var hs = (L.data.headlines || {})[ev.id];
    if (!hs || !hs.length) return '';
    var desk = window.WWNews && window.WWNews.has(ev.id);
    return '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">' + W.esc(ev.source || 'News') + '</p><h3 class="ww-card-title">In the news</h3></div>' +
      (desk ? '<button type="button" class="ww-btn is-ghost is-sm" data-action="news-open" data-story="' + W.esc(ev.id) + '">On the news desk</button>' : '') + '</div><ul class="ww-news">' +
      hs.map(function (h) {
        return '<li><span>' + W.esc(W.fmtDate(h.date)) + ' \u00b7 ' + W.esc(h.section || '') + '</span><a href="' + W.esc(h.url) + '" target="_blank" rel="noopener noreferrer">' + W.esc(h.title) + '</a></li>';
      }).join('') + '</ul><p class="ww-note">' + W.esc(ev.description || '') + ' Articles count when the topic is in their title, lead or tags.</p></article>';
  }

  // ------------------------------------------------------------------ your events: form, CSV, links
  function packEvent(e) {
    var s = JSON.stringify({ n: e.name, s: e.start, e: e.end, c: e.category, p: e.places, d: e.description || '' });
    return btoa(unescape(encodeURIComponent(s))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }
  function unpackEvent(code) {
    try {
      var j = JSON.parse(decodeURIComponent(escape(atob(code.replace(/-/g, '+').replace(/_/g, '/')))));
      return mineFrom({ name: j.n, start: j.s, end: j.e, category: j.c, places: j.p, description: j.d });
    } catch (e) { return null; }
  }
  function mineFrom(o) {
    var ev = { id: 'my-' + String(o.name || 'event').toLowerCase().replace(/[^a-z0-9]+/g, '-').slice(0, 40) + '-' + String(o.start).replace(/-/g, ''),
               name: String(o.name || '').trim(), start: String(o.start || '').trim(), end: String(o.end || o.start || '').trim(),
               category: L.data.categories.indexOf(o.category) >= 0 ? o.category : 'Other',
               places: String(o.places || 'ALL').trim() || 'ALL', description: String(o.description || '').trim(), source: 'Yours' };
    return valid(ev) ? ev : null;
  }
  function addMine(ev) {
    L.mine = L.mine.filter(function (e) { return e.id !== ev.id; }).concat([ev]);
    L.mine.sort(function (a, b) { return a.start < b.start ? -1 : 1; });
    saveMine();
  }

  function openForm(base) {
    var ev = base || { name: '', start: '', end: '', category: 'Other', places: '', description: '' };
    var sel = {}, worldwide = /(^|\s)ALL(\s|$)/i.test(ev.places || '');
    if (!worldwide && String(ev.places || '').trim()) placesOf(ev).codes.forEach(function (c) { sel[c] = true; });
    var markets = W.App.meta.markets.filter(function (m) { return m.code !== 'GLOBAL'; }).sort(function (a, b) { return a.name < b.name ? -1 : 1; });
    var regions = W.App.meta.regions.filter(function (r) { return markets.some(function (m) { return m.region === r; }); });
    var first = E.isoDay(L.panel, 1 + L.baseline), last = E.isoDay(L.panel, L.panel.days);
    var html = '<form class="ww-ev-form" novalidate><p class="ww-label">Events lab</p><h2 id="ww-sheet-title">' + (base && base.source === 'Yours' ? 'Edit your event' : 'Your own event') + '</h2>' +
      '<p class="ww-note">Anything with dates and places: a festival, a storm, a match, an election, a tour date. Dates from ' + W.fmtDate(first) + ' to ' + W.fmtDate(last) + '.</p>' +
      '<label class="ww-field"><span>Name</span><input name="name" required maxlength="90" value="' + W.esc(base && base.source !== 'Yours' ? base.name + ' (mine)' : ev.name) + '"></label>' +
      '<div class="ww-field-row"><label class="ww-field"><span>Starts</span><input type="date" name="start" required min="' + first + '" max="' + last + '" value="' + W.esc(ev.start) + '"></label>' +
      '<label class="ww-field"><span>Ends</span><input type="date" name="end" required min="' + first + '" max="' + last + '" value="' + W.esc(ev.end) + '"></label>' +
      '<label class="ww-field"><span>Category</span><select name="category">' + L.data.categories.map(function (c) { return '<option' + (c === ev.category ? ' selected' : '') + '>' + W.esc(c) + '</option>'; }).join('') + '</select></label></div>' +
      '<div class="ww-field"><span>Places</span><div class="ww-chips is-left">' +
      '<button type="button" class="ww-chip is-sm" data-place="ALL" aria-pressed="' + worldwide + '">Worldwide</button>' +
      regions.map(function (r) { return '<button type="button" class="ww-chip is-sm" data-region="' + W.esc(r) + '">' + W.esc(r) + '</button>'; }).join('') +
      '<button type="button" class="ww-chip is-sm" data-place="none">Clear</button></div>' +
      '<label class="ww-search is-block">' + '<input type="search" placeholder="Find a country" data-place-filter></label>' +
      '<div class="ww-place-grid">' + markets.map(function (m) {
        return '<label data-name="' + W.esc(m.name.toLowerCase() + ' ' + m.code.toLowerCase()) + '"><input type="checkbox" value="' + m.code + '"' + (sel[m.code] ? ' checked' : '') + '><span>' + W.esc(m.flag || '') + ' ' + W.esc(m.name) + '</span></label>';
      }).join('') + '</div><p class="ww-note" data-place-count></p></div>' +
      '<label class="ww-field"><span>Notes (optional)</span><input name="description" maxlength="200" value="' + W.esc(ev.description || '') + '"></label>' +
      '<p class="ww-form-error" role="alert" hidden></p>' +
      '<div class="ww-form-actions"><button type="button" class="ww-btn is-ghost" data-action="close-sheet">Cancel</button><button type="submit" class="ww-btn is-primary">Run the experiment</button></div></form>';
    W.Sheet.custom(html, function (body) {
      var form = W.$('form', body), grid = W.$('.ww-place-grid', body), all = W.$('[data-place="ALL"]', body);
      var count = function () {
        var n = W.$$('input[type=checkbox]:checked', grid).length, ww = all.getAttribute('aria-pressed') === 'true';
        W.$('[data-place-count]', body).textContent = ww ? 'Worldwide: every country, compared with the weeks before.' : n ? n + (n > 1 ? ' countries' : ' country') + ' selected, compared with the other ' + (markets.length - n) + '.' : 'Pick at least one country, a region, or Worldwide.';
      };
      body.addEventListener('click', function (e) {
        var b = e.target.closest('[data-place], [data-region]');
        if (!b) return;
        if (b.getAttribute('data-place') === 'ALL') { var on = all.getAttribute('aria-pressed') !== 'true'; all.setAttribute('aria-pressed', on); if (on) W.$$('input[type=checkbox]', grid).forEach(function (c) { c.checked = false; }); }
        else if (b.getAttribute('data-place') === 'none') { all.setAttribute('aria-pressed', 'false'); W.$$('input[type=checkbox]', grid).forEach(function (c) { c.checked = false; }); }
        else { all.setAttribute('aria-pressed', 'false'); var r = b.getAttribute('data-region'); markets.forEach(function (m) { if (m.region === r) W.$('input[value="' + m.code + '"]', grid).checked = true; }); }
        count();
      });
      grid.addEventListener('change', function () { all.setAttribute('aria-pressed', 'false'); count(); });
      W.$('[data-place-filter]', body).addEventListener('input', function (e) {
        var q = e.target.value.toLowerCase();
        W.$$('label', grid).forEach(function (l) { l.hidden = q && l.getAttribute('data-name').indexOf(q) < 0; });
      });
      count();
      form.addEventListener('submit', function (e) {
        e.preventDefault();
        var f = form.elements, err = W.$('.ww-form-error', body);
        var places = all.getAttribute('aria-pressed') === 'true' ? 'ALL' : W.$$('input[type=checkbox]:checked', grid).map(function (c) { return c.value; }).join(' ');
        var msg = !f.name.value.trim() ? 'Give the event a name.' : !f.start.value || !f.end.value ? 'Pick both dates.' :
          f.end.value < f.start.value ? 'The event ends before it starts.' : f.start.value < first || f.end.value > last ? 'The dates must fall between ' + W.fmtDate(first) + ' and ' + W.fmtDate(last) + '.' :
          !places ? 'Pick at least one country, a region, or Worldwide.' : '';
        if (msg) { err.textContent = msg; err.hidden = false; return; }
        var evn = mineFrom({ name: f.name.value, start: f.start.value, end: f.end.value, category: f.category.value, places: places, description: f.description.value });
        if (base && base.source === 'Yours' && base.id !== evn.id) L.mine = L.mine.filter(function (x) { return x.id !== base.id; });
        addMine(evn);
        W.Sheet.close();
        L.source = 'mine'; W.setSeg('evsource', 'mine');
        renderList();
        select(evn.id);
        W.toast('Experiment ready: ' + evn.name);
      });
      setTimeout(function () { form.elements.name.focus(); }, 50);
    });
  }

  function parseCsv(text) {
    var rows = [], row = [], cell = '', q = false;
    text = text.replace(/^\ufeff/, '');
    for (var i = 0; i < text.length; i++) {
      var ch = text[i];
      if (q) { if (ch === '"') { if (text[i + 1] === '"') { cell += '"'; i++; } else q = false; } else cell += ch; }
      else if (ch === '"') q = true;
      else if (ch === ',' || ch === ';') { row.push(cell); cell = ''; }
      else if (ch === '\n' || ch === '\r') { if (ch === '\r' && text[i + 1] === '\n') i++; row.push(cell); rows.push(row); row = []; cell = ''; }
      else cell += ch;
    }
    if (cell || row.length) { row.push(cell); rows.push(row); }
    return rows.filter(function (r) { return r.some(function (c) { return c.trim(); }); });
  }
  function importCsv(file) {
    var rd = new FileReader();
    rd.onload = function () {
      var rows = parseCsv(String(rd.result)), head = (rows.shift() || []).map(function (h) { return h.trim().toLowerCase(); });
      var col = function (n) { return head.indexOf(n); };
      if (col('name') < 0 || col('start') < 0) { W.toast('The CSV needs name and start columns'); return; }
      var ok = 0, bad = 0;
      rows.forEach(function (r) {
        var g = function (n) { var i = col(n); return i >= 0 ? (r[i] || '').trim() : ''; };
        var ev = mineFrom({ name: g('name'), start: g('start'), end: g('end') || g('start'), category: g('category'), places: g('places') || 'ALL', description: g('description') });
        if (ev) { addMine(ev); ok++; } else bad++;
      });
      L.source = 'mine'; W.setSeg('evsource', 'mine'); renderList();
      W.toast('Imported ' + ok + ' event' + (ok === 1 ? '' : 's') + (bad ? ' (' + bad + ' skipped: check the dates)' : ''));
    };
    rd.readAsText(file);
  }
  function exportCsv() {
    if (!L.mine.length) { W.toast('No events of yours to export yet'); return; }
    var q = function (s) { s = String(s == null ? '' : s); return /[",\n;]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
    var csv = 'name,start,end,category,places,description\n' + L.mine.map(function (e) { return [e.name, e.start, e.end, e.category, e.places, e.description].map(q).join(','); }).join('\n') + '\n';
    var a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv' }));
    a.download = 'worldwrapped-events.csv';
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
  }

  // ------------------------------------------------------------------ wiring
  function render() {
    renderList();
    if (!L.selected) {
      // open on the strongest clear result among local events, else the first event listed
      var list = listed(), best = null;
      list.forEach(function (e) {
        if (e.verdict === 'clear' && !/(^|\s)ALL(\s|$)/i.test(e.places) && (!best || Math.abs(e.z) > Math.abs(best.z))) best = e;
      });
      var first = best || list[0];
      if (first) select(first.id, { silent: true });
    } else if (!L.result) run();
  }

  function init(api) {
    W = api; E = window.WWEngine;
    if (!W.App.data.events || !E) return;
    L.data = normalise(W.App.data.events);
    L.data.metrics = L.data.metrics || [];
    loadMine();
    var root = W.App.root;
    var h = W.readHash();
    if (h.ev) {
      if (h.ev.indexOf('my:') === 0) { var ev = unpackEvent(h.ev.slice(3)); if (ev) { addMine(ev); L.source = 'mine'; L.selected = ev.id; } }
      else if (L.data.byId[h.ev]) { L.selected = h.ev; L.source = L.data.byId[h.ev].source === 'Curated' ? 'curated' : 'news'; }
      W.setSeg('evsource', L.source);
    }
    W.App.segHandlers.evsource = function (v) { L.source = v; L.cat = 'all'; renderList(); };
    W.App.segHandlers.evbase = function (v) { L.baseline = +v; run(); };
    W.App.actions['ev-new'] = function () { loadPanel().then(function () { openForm(null); }); };
    W.App.actions['ev-edit'] = function () { var ev = find(L.selected); if (ev) loadPanel().then(function () { openForm(ev); }); };
    W.App.actions['ev-delete'] = function () {
      L.mine = L.mine.filter(function (e) { return e.id !== L.selected; }); saveMine();
      L.selected = null; L.result = null; delete W.App.hash.ev; W.writeHash(); render(); W.toast('Event deleted');
    };
    W.App.actions['ev-import'] = function () { W.$('[data-ev-file]', root).click(); };
    W.App.actions['ev-export'] = exportCsv;
    var file = W.$('[data-ev-file]', root);
    if (file) file.addEventListener('change', function () { if (file.files[0]) importCsv(file.files[0]); file.value = ''; });
    root.addEventListener('click', function (e) {
      var row = e.target.closest('[data-ev]');
      if (row && root.contains(row)) { select(row.getAttribute('data-ev')); return; }
      var cat = e.target.closest('[data-ev-cat]');
      if (cat) { L.cat = cat.getAttribute('data-ev-cat'); renderList(); return; }
      var mt = e.target.closest('[data-ev-metric]');
      if (mt) { L.metric = mt.getAttribute('data-ev-metric'); renderFingerprint(); renderChart(); renderDots(); }
    });
    var input = W.$('[data-search="events"]', root);
    if (input) input.addEventListener('input', W.debounce(function () { L.query = input.value.trim(); renderList(); }, 150));
    W.Lazy.register('events', render);
    window.WWEvents = {
      lab: L, select: select, run: run, openForm: openForm,
      // from the news desk: open a catalogue event, or prefill the form with a story's dates and places
      open: function (id) {
        var ev = find(id);
        if (!ev) return false;
        L.source = ev.source === 'Curated' ? 'curated' : ev.source === 'Yours' ? 'mine' : 'news';
        L.cat = 'all'; W.setSeg('evsource', L.source);
        renderList(); select(id);
        return true;
      },
      test: function (base) { loadPanel().then(function () { openForm(base); }); }
    };
  }

  window.WWModules = (window.WWModules || []).concat([{ name: 'events', init: init }]);
})();
