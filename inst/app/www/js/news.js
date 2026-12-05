/* WorldWrapped news desk (plugs into worldwrapped.js through window.WWModules).
 * Stories are spikes in a topic's coverage across every outlet the desk reads (R/news_desk.R). Each
 * card shows who told it (a coverage bar: ownership, framing, where the outlets are based, or lean
 * when the registry rates it), how loud it was, where it happened, its blind spots, and what the
 * charts did meanwhile (the Events lab's test). A story opens in the sheet with its timeline and
 * headlines. In Shiny, "Fetch latest" reads the sources now and redraws the desk.
 * Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to re-parse. */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var W, N = { data: null, cat: 'all', query: '', sort: 'latest', bars: 'ownership', limit: 12, byId: {}, outside: false };
  var COUNTRY = { GB: 'United Kingdom', US: 'United States', QA: 'Qatar', DE: 'Germany', FR: 'France', CA: 'Canada',
                  AU: 'Australia', BR: 'Brazil', ES: 'Spain', JP: 'Japan', IN: 'India', CN: 'China', RU: 'Russia' };

  // ------------------------------------------------------------------ data
  function normalise(d) {
    var rows = W.rows;
    d.outlets = rows(d.outlets); d.sources = rows(d.sources); d.topics = rows(d.topics); d.flags = rows(d.flags);
    d.outletBy = {}; d.outlets.forEach(function (o) { d.outletBy[o.outlet] = o; });
    d.flagBy = {}; d.flags.forEach(function (f) { d.flagBy[f.id] = f; });
    N.byId = {};
    d.stories.forEach(function (s) {
      s.headlines = rows(s.headlines || []);
      s.flagList = String(s.flags || '').split(' ').filter(Boolean);
      s.placeList = String(s.places || '').split(' ').filter(Boolean);
      N.byId[s.id] = s;
    });
    d.oneOutlet = d.outlets.length <= 1;
    return d;
  }
  function counts(str) {
    if (!str) return [];
    return String(str).split('|').map(function (kv) { var i = kv.lastIndexOf(':'); return { k: kv.slice(0, i), n: +kv.slice(i + 1) }; });
  }
  function flagOf(cc) {
    cc = String(cc || '').toUpperCase();
    if (!/^[A-Z]{2}$/.test(cc)) return '';
    return String.fromCodePoint(0x1F1E6 + cc.charCodeAt(0) - 65, 0x1F1E6 + cc.charCodeAt(1) - 65);
  }
  function countryName(cc) { var m = W.App.meta.marketBy[cc]; return m ? m.name : COUNTRY[cc] || cc || 'Unknown'; }
  function outletName(o) { var r = N.data.outletBy[o]; return r ? r.name : o; }
  function catColour(c) { var ev = W.App.data.events; return (ev && ev.colours && ev.colours[c]) || 'var(--ww-neutral)'; }
  function colour(kind, key, i) {
    var C = N.data.colours || {};
    if (kind === 'ownership') return (C.ownership || {})[key] || 'var(--ww-neutral)';
    if (kind === 'frame') return (C.frames || {})[key] || 'var(--ww-neutral)';
    if (kind === 'lean') return ['#1c7ed6', '#5e5ce6', '#868e96', '#e8590c', '#c92a2a'][i % 5];
    var cs = C.countries || ['#5e5ce6'];
    return cs[i % cs.length];
  }
  function range(s) {
    var a = W.parseDate(s.start), b = W.parseDate(s.end);
    if (s.start === s.end) return W.fmtDate(s.start);
    var sameM = a.getUTCMonth() === b.getUTCMonth() && a.getUTCFullYear() === b.getUTCFullYear();
    return sameM ? a.getUTCDate() + '\u2013' + W.fmtDate(s.end) : W.fmtDate(s.start) + ' \u2013 ' + W.fmtDate(s.end);
  }
  function placesText(s, short) {
    if (!s.placeList.length) return 'Worldwide';
    var names = s.placeList.map(countryName);
    if (short && names.length > 2) return names.slice(0, 2).join(', ') + ' +' + (names.length - 2);
    return names.join(', ');
  }
  function metricMeta(key) {
    var ev = W.App.data.events, ms = ev ? W.rows(ev.metrics) : [];
    return ms.filter(function (m) { return m.key === key; })[0] || { key: key, label: key, up: 'higher', down: 'lower' };
  }
  function delta(key, v) {
    if (!W.num(v)) return '\u2013';
    var sign = v > 0 ? '+' : '\u2212';
    return key === 'tempo' ? sign + Math.abs(v).toFixed(1) + ' BPM' : sign + Math.abs(v * 100).toFixed(1) + ' pts';
  }

  // ------------------------------------------------------------------ coverage bars
  var BAR_LABEL = { ownership: 'Ownership', frame: 'Framing', country: 'Based in', lean: 'Lean' };
  function barParts(kind, s) {
    if (kind === 'ownership') return counts(s.by_ownership);
    if (kind === 'frame') return counts(s.by_frame);
    if (kind === 'country') return counts(s.by_country).map(function (p) { return { k: p.k, n: p.n, label: flagOf(p.k) + ' ' + countryName(p.k) }; });
    return counts(s.by_lean);
  }
  function stack(kind, s, big) {
    var parts = barParts(kind, s), total = parts.reduce(function (a, p) { return a + p.n; }, 0);
    if (kind === 'lean' && (!N.data.rated || !total)) {
      return '<div class="ww-nd-stack is-empty' + (big ? ' is-big' : '') + '" title="Not rated"><i style="flex-grow:1"></i></div>' +
        '<p class="ww-nd-stack-key">Not rated: WorldWrapped does not score outlets\u2019 politics' + (big ? '. Add a lean and its source to the registry to see this bar.' : '') + '</p>';
    }
    if (!total) return '';
    var segs = parts.map(function (p, i) {
      var lab = p.label || p.k;
      return '<i style="flex-grow:' + p.n + ';--c:' + colour(kind, p.k, i) + '" title="' + W.esc(lab + ': ' + p.n + ' (' + Math.round(100 * p.n / total) + '%)') + '"></i>';
    }).join('');
    var key = parts.slice(0, big ? 8 : 2).map(function (p, i) {
      return '<span><i style="--c:' + colour(kind, p.k, i) + '"></i>' + W.esc(p.label || p.k) + ' ' + Math.round(100 * p.n / total) + '%</span>';
    }).join('') + (!big && parts.length > 2 ? '<span class="is-more">+' + (parts.length - 2) + '</span>' : '');
    return '<div class="ww-nd-stack' + (big ? ' is-big' : '') + '" role="img" aria-label="' + W.esc(BAR_LABEL[kind] + ': ' + parts.map(function (p) { return (p.label || p.k) + ' ' + p.n; }).join(', ')) + '">' + segs + '</div>' +
      '<p class="ww-nd-stack-key">' + key + '</p>';
  }

  // ------------------------------------------------------------------ badges
  function musicBadge(s) {
    if (!s.verdict) return '<span class="ww-ev-badge is-out" title="The charts\u2019 data does not cover these days">outside the charts\u2019 period</span>';
    if (s.verdict === 'clear' || s.verdict === 'weak') {
      var m = metricMeta(s.metric);
      return '<span class="ww-ev-badge is-' + s.verdict + '" title="What the charts did (Events lab)">Charts: ' + W.esc(m.label) + ' ' + (s.effect > 0 ? '\u2191' : '\u2193') + '</span>';
    }
    return '<span class="ww-ev-badge" title="What the charts did (Events lab)">Charts: no clear change</span>';
  }
  function blindBadges(s) {
    return s.flagList.filter(function (f) { return f !== 'charts-moved' && !(f === 'one-outlet' && N.data.oneOutlet); }).map(function (f) {
      var fl = N.data.flagBy[f] || { label: f, what: '' };
      return '<span class="ww-nd-flag is-' + W.esc(f) + '" title="' + W.esc(fl.what) + '">' + W.esc(fl.label) + '</span>';
    }).join('');
  }

  // ------------------------------------------------------------------ the list
  // The period pill filters the desk like the charts: a year, or the charts' whole period. Stories
  // from outside the charts' days (when the news reaches further) are one click away.
  function chartsSpan() { var ev = W.App.data.events; return ev ? [ev.first, ev.last] : null; }
  function inCharts(s) { var c = chartsSpan(); return !c || (s.end >= c[0] && s.start <= c[1]); }
  function inPeriod(s) {
    var y = W.App.period;
    if (y && y !== 'all') return s.end >= y + '-01-01' && s.start <= y + '-12-31' && (N.outside || inCharts(s));
    return N.outside || inCharts(s);
  }
  function blindScore(s) {
    return s.flagList.filter(function (f) { return f !== 'charts-moved' && !(f === 'one-outlet' && N.data.oneOutlet); }).length;
  }
  function listed() {
    var q = N.query.toLowerCase();
    var out = N.data.stories.filter(inPeriod).filter(function (s) { return N.cat === 'all' || s.category === N.cat; }).filter(function (s) {
      if (!q) return true;
      var hay = (s.title + ' ' + s.label + ' ' + s.category + ' ' + placesText(s) + ' ' + counts(s.by_outlet).map(function (p) { return outletName(p.k) + ' ' + p.k; }).join(' ')).toLowerCase();
      return hay.indexOf(q) >= 0;
    });
    var vrank = { clear: 0, weak: 1, none: 2, '': 3 };
    var by = {
      latest: function (a, b) { return a.start < b.start ? 1 : a.start > b.start ? -1 : 0; },
      biggest: function (a, b) { return b.articles - a.articles || b.ratio - a.ratio; },
      moved: function (a, b) { return vrank[a.verdict] - vrank[b.verdict] || Math.abs(b.z || 0) - Math.abs(a.z || 0); },
      blind: function (a, b) { return blindScore(b) - blindScore(a) || b.ratio - a.ratio; }
    };
    return out.sort(by[N.sort] || by.latest);
  }
  function card(s) {
    var facts = [W.plural(s.articles, 'article'), W.plural(s.outlets, 'outlet'), '\u00d7' + (W.num(s.ratio) ? s.ratio.toFixed(1) : '\u2013') + ' usual at the peak'];
    var flags = s.placeList.slice(0, 4).map(function (c) { return '<span title="' + W.esc(countryName(c)) + '">' + flagOf(c) + '</span>'; }).join('');
    return '<article class="ww-card ww-nd-card" data-nd-story="' + W.esc(s.id) + '" tabindex="0" role="button" aria-label="' + W.esc(s.label + ': ' + s.title) + '">' +
      '<p class="ww-label"><i class="ww-ev-dot" style="--c:' + catColour(s.category) + '"></i>' + W.esc(s.label) + ' \u00b7 ' + W.esc(range(s)) + '</p>' +
      '<h3 class="ww-nd-title">' + W.esc(s.title) + '</h3>' +
      '<p class="ww-nd-where">' + (flags ? '<span class="ww-nd-flags">' + flags + '</span>' : '') + W.esc(placesText(s, true)) + '</p>' +
      '<div class="ww-nd-cover"><span class="ww-label">' + BAR_LABEL[N.bars] + '</span>' + stack(N.bars, s) + '</div>' +
      '<p class="ww-nd-facts">' + facts.map(function (f) { return '<span>' + W.esc(f) + '</span>'; }).join('') + '</p>' +
      '<div class="ww-nd-badges">' + musicBadge(s) + blindBadges(s) + '</div>' +
      '</article>';
  }
  function renderCats() {
    var box = W.$('[data-nd-cats]', W.App.root);
    if (!box) return;
    var base = N.data.stories.filter(inPeriod), present = {};
    base.forEach(function (s) { present[s.category] = (present[s.category] || 0) + 1; });
    if (N.cat !== 'all' && !present[N.cat]) N.cat = 'all';
    var y = W.App.period, out = N.data.stories.filter(function (s) { return !inCharts(s) && (!y || y === 'all' || (s.end >= y + '-01-01' && s.start <= y + '-12-31')); }).length;
    box.innerHTML = '<button type="button" class="ww-chip is-sm" aria-pressed="' + (N.cat === 'all') + '" data-nd-cat="all">All \u00b7 ' + base.length + '</button>' +
      Object.keys(present).sort().map(function (c) {
        return '<button type="button" class="ww-chip is-sm" aria-pressed="' + (N.cat === c) + '" data-nd-cat="' + W.esc(c) + '"><i class="ww-ev-dot" style="--c:' + catColour(c) + '"></i>' + W.esc(c) + ' \u00b7 ' + present[c] + '</button>';
      }).join('') +
      (out ? '<button type="button" class="ww-chip is-sm ww-nd-outside" aria-pressed="' + N.outside + '" data-nd-outside="1" title="Stories from days the charts do not cover: no music comparison">' +
        (N.outside ? 'Including ' : 'Also ') + out + ' outside the charts\u2019 period</button>' : '');
  }
  function renderGrid() {
    var box = W.$('[data-nd-grid]', W.App.root), more = W.$('.ww-nd-more', W.App.root);
    if (!box) return;
    var list = listed(), period = W.App.period;
    box.innerHTML = list.length ? list.slice(0, N.limit).map(card).join('') :
      '<p class="ww-empty">No story matches' + (period !== 'all' ? ' in ' + W.esc(period) + ' (the period pill filters the desk)' : '') + '.</p>';
    if (more) more.hidden = list.length <= N.limit;
  }
  function renderBanner() {
    var b = W.$('[data-nd-banner]', W.App.root);
    if (!b) return;
    if (!N.data.oneOutlet) { b.hidden = true; return; }
    var o = N.data.outlets[0], live = W.App.mode === 'shiny';
    b.hidden = false;
    b.innerHTML = '<b>One outlet in this build.</b> Every story here was told by ' + W.esc(o ? o.name : 'one outlet') +
      ', so the bars compare its own desks and framings, not outlets. ' +
      (live ? 'Fetch latest reads the other registered sources now.' : 'The Shiny app fetches the other registered sources; the next build bakes them in.') +
      ' <button type="button" class="ww-link" data-action="news-sources">See the sources \u2192</button>';
  }
  function renderStats() {
    var d = N.data, set = function (k, v) { var el = W.$('[data-nd-stat="' + k + '"]', W.App.root); if (el) el.textContent = v; };
    set('stories', W.fmtInt(d.stories.length)); set('articles', W.fmtInt(d.articles)); set('outlets', W.fmtInt(d.outlets.length));
    set('sources', W.fmtInt(d.sources.filter(function (s) { return s.articles > 0; }).length));
  }

  // ------------------------------------------------------------------ coverage by week
  function renderRiver() {
    var box = W.$('[data-nd-river]', W.App.root), legend = W.$('[data-nd-legend]', W.App.root);
    if (!box) return;
    var cv = N.data.coverage, cats = Object.keys(cv.categories || {});
    if (!cats.length) { box.innerHTML = '<p class="ww-empty">No coverage to draw.</p>'; return; }
    var size = W.sizeOf(box, renderRiver);
    if (!size) return;
    var w = size.w, h = 150, n = cv.weeks, start = W.parseDate(cv.start).getTime();
    var tot = []; for (var i = 0; i < n; i++) tot.push(cats.reduce(function (a, c) { return a + (cv.categories[c][i] || 0); }, 0));
    var max = Math.max.apply(null, tot.concat([1])), bw = w / n, y = W.App.period;
    var svg = '<svg width="' + w + '" height="' + (h + 20) + '" viewBox="0 0 ' + w + ' ' + (h + 20) + '" aria-hidden="true">';
    var span = chartsSpan();
    if (span) {
      var x0 = Math.max(0, (W.parseDate(span[0]).getTime() - start) / (7 * 864e5) * bw), x1 = Math.min(w, (W.parseDate(span[1]).getTime() - start) / (7 * 864e5) * bw + bw);
      if (x1 > x0) svg += '<rect class="ww-nd-river-span" x="' + x0.toFixed(1) + '" y="0" width="' + (x1 - x0).toFixed(1) + '" height="' + h + '" rx="6"/>' +
        '<text class="ww-axis is-span" x="' + (x0 + 8).toFixed(1) + '" y="14">The charts\u2019 period</text>';
    }
    for (i = 0; i < n; i++) {
      var day = new Date(start + i * 7 * 864e5), iso = day.toISOString().slice(0, 10), yr = iso.slice(0, 4);
      var dim = y && y !== 'all' && yr !== y, y0 = h;
      svg += '<g data-nd-week="' + i + '"' + (dim ? ' opacity=".28"' : '') + '><rect x="' + (i * bw).toFixed(1) + '" y="0" width="' + Math.max(bw, 1).toFixed(1) + '" height="' + h + '" fill="transparent"/>';
      cats.forEach(function (c) {
        var v = cv.categories[c][i] || 0; if (!v) return;
        var hh = v / max * (h - 6);
        y0 -= hh;
        svg += '<rect x="' + (i * bw + 0.5).toFixed(1) + '" y="' + y0.toFixed(1) + '" width="' + Math.max(bw - 1, 0.8).toFixed(1) + '" height="' + hh.toFixed(1) + '" fill="' + catColour(c) + '"/>';
      });
      svg += '</g>';
      if (iso.slice(5, 10) <= '01-07' && iso.slice(8, 10) <= '07') svg += '<text x="' + (i * bw).toFixed(1) + '" y="' + (h + 15) + '" class="ww-axis">' + yr + '</text>';
    }
    svg += '</svg>';
    box.innerHTML = svg;
    box.onmousemove = function (e) {
      var g = e.target.closest && e.target.closest('[data-nd-week]');
      if (!g) { W.Tip.hide(); return; }
      var k = +g.getAttribute('data-nd-week'), d0 = new Date(start + k * 7 * 864e5).toISOString().slice(0, 10);
      var rowsH = cats.filter(function (c) { return cv.categories[c][k]; }).map(function (c) { return '<span><i class="ww-ev-dot" style="--c:' + catColour(c) + '"></i> ' + W.esc(c) + ' <b>' + cv.categories[c][k] + '</b></span>'; }).join('<br>');
      W.Tip.show('<b>Week of ' + W.fmtDate(d0) + '</b><br>' + (rowsH || 'No on-topic articles'), e.clientX, e.clientY);
    };
    box.onmouseleave = function () { W.Tip.hide(); };
    if (legend) legend.innerHTML = cats.map(function (c) { return '<span><i style="--c:' + catColour(c) + '"></i>' + W.esc(c) + '</span>'; }).join('');
  }

  function render() {
    renderStats(); renderBanner(); renderCats(); renderGrid(); renderRiver();
    var f = W.$('.ww-nd-fetch', W.App.root);
    if (f && W.App.mode !== 'shiny') { f.disabled = true; f.title = 'Fetching needs the Shiny app: this file is a snapshot'; }
  }

  // ------------------------------------------------------------------ one story
  function timeline(s) {
    var t = s.timeline || {}, c = [].concat(t.counts || []), n = c.length;
    if (!n) return '';
    var w = 600, h = 120, bw = w / n, max = Math.max.apply(null, c.concat([1])), t0 = W.parseDate(t.start).getTime();
    var a = Math.round((W.parseDate(s.start).getTime() - t0) / 864e5), b = Math.round((W.parseDate(s.end).getTime() - t0) / 864e5);
    var svg = '<svg class="ww-nd-tl" viewBox="0 0 ' + w + ' ' + (h + 18) + '" preserveAspectRatio="none" role="img" aria-label="Articles per day around the story">' +
      '<rect x="' + (a * bw).toFixed(1) + '" y="0" width="' + ((b - a + 1) * bw).toFixed(1) + '" height="' + h + '" class="ww-nd-tl-window"/>';
    c.forEach(function (v, i) {
      var hh = v / max * (h - 8);
      svg += '<rect x="' + (i * bw + 1).toFixed(1) + '" y="' + (h - hh).toFixed(1) + '" width="' + Math.max(bw - 2, 1).toFixed(1) + '" height="' + hh.toFixed(1) + '" class="' + (i >= a && i <= b ? 'is-in' : 'is-out') + '"><title>' +
        W.fmtDate(new Date(t0 + i * 864e5).toISOString().slice(0, 10)) + ': ' + v + '</title></rect>';
    });
    svg += '</svg>';
    return '<div class="ww-nd-tl-box">' + svg + '<p class="ww-nd-tl-axis"><span>' + W.fmtDate(t.start) + '</span><span>' + W.fmtDate(new Date(t0 + (n - 1) * 864e5).toISOString().slice(0, 10)) + '</span></p></div>';
  }
  function musicHtml(s) {
    var EV = window.WWEvents, ev = W.App.data.events;
    var inLab = s.event && EV && EV.lab && EV.lab.data && EV.lab.data.byId[s.event];
    var first = ev ? ev.first : null, last = ev ? ev.last : null;
    var btn = inLab ? '<button type="button" class="ww-btn is-primary is-sm" data-action="news-to-lab" data-ev="' + W.esc(s.event) + '">Open in the Events lab</button>' :
      s.verdict && EV ? '<button type="button" class="ww-btn is-ghost is-sm" data-action="news-test" data-story="' + W.esc(s.id) + '">Test it in the Events lab</button>' : '';
    var who = !s.placeList.length ? 'The world\u2019s charts' : s.placeList.length === 1 ? 'The charts of ' + countryName(s.placeList[0]) : 'The charts of ' + s.placeList.length + ' places';
    var body;
    if (!s.verdict) body = '<p>These days fall outside the charts\u2019 data' + (first ? ' (' + W.fmtDate(first) + ' to ' + W.fmtDate(last) + ')' : '') + ', so there is nothing to compare.</p>';
    else if (s.verdict === 'none') body = '<p>' + W.esc(who) + ' did not change more than in ordinary weeks' + (W.num(s.p) ? ' (p = ' + s.p.toFixed(2) + ', family-wise)' : '') + '.</p>';
    else {
      var m = metricMeta(s.metric);
      body = '<p><b>' + W.esc(who) + ' got ' + W.esc(s.effect > 0 ? m.up : m.down) + '</b> (' + W.esc(m.label) + ' ' + delta(s.metric, s.effect) + ' against the other countries), ' +
        (s.verdict === 'clear' ? 'a clear change' : 'a weak one') + (W.num(s.p) ? ': stronger than ' + Math.round(100 * (1 - s.p)) + '% of ordinary windows' : '') + '.</p>';
    }
    return '<article class="ww-card ww-nd-music is-' + (s.verdict || 'out') + '"><p class="ww-label">What the charts did</p>' + body +
      '<p class="ww-note">A change during a story is not proof the story caused it.</p>' + (btn ? '<div class="ww-nd-actions">' + btn + '</div>' : '') + '</article>';
  }
  function openStory(id, opts) {
    var s = N.byId[id];
    if (!s) return false;
    var flags = s.flagList.filter(function (f) { return f !== 'charts-moved'; }).map(function (f) {
      var fl = N.data.flagBy[f] || { label: f, what: '' };
      return '<li><b>' + W.esc(fl.label) + '.</b> ' + W.esc(fl.what) + '</li>';
    }).join('');
    var heads = s.headlines.map(function (h) {
      return '<li><span>' + W.esc(W.fmtDate(h.date)) + ' \u00b7 ' + W.esc(outletName(h.outlet)) + (h.section ? ' \u00b7 ' + W.esc(h.section) : '') +
        ' <em class="ww-nd-frame" style="--c:' + colour('frame', h.frame) + '">' + W.esc(h.frame) + '</em></span>' +
        '<a href="' + W.esc(h.url) + '" target="_blank" rel="noopener noreferrer">' + W.esc(h.title) + '</a></li>';
    }).join('');
    var places = s.placeList.length ? s.placeList.map(function (c) { return '<span class="ww-chip is-sm is-static">' + flagOf(c) + ' ' + W.esc(countryName(c)) + '</span>'; }).join('') :
      '<span class="ww-chip is-sm is-static">Worldwide</span>';
    var local = W.num(s.local) ? '<p class="ww-note">' + Math.round(100 * s.local) + '% of the articles came from outlets based there.</p>' : '';
    var desks = counts(s.by_desk).slice(0, 6).map(function (p) { return '<span class="ww-chip is-sm is-static">' + W.esc(p.k) + ' \u00b7 ' + p.n + '</span>'; }).join('');
    var html = '<div class="ww-nd-sheet"><p class="ww-label"><i class="ww-ev-dot" style="--c:' + catColour(s.category) + '"></i>' + W.esc(s.category) + ' \u00b7 ' + W.esc(s.label) + '</p>' +
      '<h2 id="ww-sheet-title">' + W.esc(s.title) + '</h2>' +
      '<p class="ww-nd-meta">' + W.esc(range(s)) + ' \u00b7 ' + W.plural(s.days, 'day') + ' \u00b7 ' + W.plural(s.articles, 'article') + ' from ' + W.plural(s.outlets, 'outlet') + '</p>' +
      '<div class="ww-sheet-stats"><div><b>\u00d7' + (W.num(s.ratio) ? s.ratio.toFixed(1) : '\u2013') + '</b><span>the usual coverage at the peak (' + s.peak_count + ' articles on ' + W.esc(W.fmtDate(s.peak)) + ')</span></div>' +
      '<div><b>' + s.after + '</b><span>of the next 14 days still had coverage</span></div>' +
      '<div><b>' + s.outlets + '</b><span>' + (s.outlets === 1 ? 'outlet' : 'outlets') + '</span></div>' +
      '<div><b>' + (s.placeList.length || 'All') + '</b><span>' + (s.placeList.length === 1 ? 'place' : 'places') + '</span></div></div>' +
      '<p class="ww-label">Coverage, day by day</p>' + timeline(s) +
      '<div class="ww-nd-sheet-grid"><div><p class="ww-label">Who told it</p>' +
      ['ownership', 'country', 'frame', 'lean'].map(function (k) { return '<div class="ww-nd-cover is-big"><span class="ww-label">' + BAR_LABEL[k] + '</span>' + stack(k, s, true) + '</div>'; }).join('') +
      (desks ? '<p class="ww-label">Desks</p><div class="ww-chips is-left">' + desks + '</div>' : '') + '</div>' +
      '<div><p class="ww-label">Where</p><div class="ww-chips is-left">' + places + '</div>' + local +
      (flags ? '<p class="ww-label">Blind spots</p><ul class="ww-nd-blind">' + flags + '</ul>' : '') + musicHtml(s) + '</div></div>' +
      '<p class="ww-label">Headlines</p><ul class="ww-news">' + heads + '</ul></div>';
    W.Sheet.custom(html);
    W.Sheet.onclose = function () { delete W.App.hash.ns; W.writeHash(); };
    W.App.hash.ns = id;
    if (!(opts && opts.silent)) W.writeHash();
    return true;
  }

  // ------------------------------------------------------------------ sources and fetching
  function sourcesSheet() {
    var d = N.data, live = W.App.mode === 'shiny';
    var rowsH = d.sources.map(function (s) {
      return '<tr><td><b>' + W.esc(s.name) + '</b><span>' + W.esc(s.domain) + '</span></td><td>' + (s.country ? flagOf(s.country) + ' ' + W.esc(s.country) : '\u2013') + '</td>' +
        '<td><i class="ww-ev-dot" style="--c:' + colour('ownership', s.ownership) + '"></i> ' + W.esc(s.ownership) + (s.owner ? '<span>' + W.esc(s.owner) + '</span>' : '') + '</td>' +
        '<td>' + W.esc(s.focus) + '</td><td>' + W.esc(s.connector) + '</td><td>' + (s.lean ? W.esc(s.lean) + '<span>' + W.esc(s.lean_source) + '</span>' : '<span>not rated</span>') + '</td>' +
        '<td class="is-' + (s.articles > 0 ? 'in' : s.status === 'needs a key' ? 'key' : 'out') + '">' + (s.articles > 0 ? W.fmtInt(s.articles) + ' articles' : W.esc(s.status)) + '</td></tr>';
    }).join('');
    var html = '<div class="ww-nd-sheet"><p class="ww-label">News desk</p><h2 id="ww-sheet-title">The sources</h2>' +
      '<p class="ww-note">The registry lives in <code>inst/extdata/news/sources.csv</code>. Add a row to add an outlet (an RSS, Atom or RDF feed works). ' +
      'Ownership comes from each outlet\u2019s own disclosures. Political lean is left empty on purpose: fill <code>lean</code> and <code>lean_source</code> with a published rating to see lean bars.</p>' +
      '<div class="ww-nd-table"><table><thead><tr><th>Source</th><th>Based in</th><th>Ownership</th><th>Focus</th><th>Connector</th><th>Lean</th><th>In this build</th></tr></thead><tbody>' + rowsH + '</tbody></table></div>' +
      (live ? '<div class="ww-form-actions"><button type="button" class="ww-btn is-primary" data-action="news-fetch">Fetch latest\u2026</button></div>' : '') + '</div>';
    W.Sheet.custom(html);
  }
  function fetchSheet() {
    if (W.App.mode !== 'shiny') { W.toast('Fetching needs the Shiny app: this file is a snapshot'); return; }
    var d = N.data;
    var group = function (title, filter, checked) {
      var xs = d.sources.filter(filter);
      return xs.length ? '<fieldset class="ww-nd-fs"><legend>' + title + '</legend>' + xs.map(function (s) {
        var key = s.status === 'needs a key';
        return '<label><input type="checkbox" value="' + W.esc(s.id) + '"' + (checked(s) && !key ? ' checked' : '') + (key ? ' disabled' : '') + '> ' + W.esc(s.name) +
          (key ? ' <span>(needs ' + W.esc(s.key_env) + ')</span>' : s.connector === 'gdelt' ? ' <span>(slow: five seconds per topic)</span>' : '') + '</label>';
      }).join('') + '</fieldset>' : '';
    };
    var html = '<form class="ww-ev-form ww-nd-fetch-form" novalidate><p class="ww-label">News desk</p><h2 id="ww-sheet-title">Fetch the latest news</h2>' +
      '<p class="ww-note">The server reads each source now, keeps the articles that match the desk\u2019s topics, adds them to its news cache and redraws the desk for you. ' +
      'Feeds give their latest items; the APIs search the window below. A source that fails is reported and skipped.</p>' +
      group('Feeds (RSS, Atom, RDF)', function (s) { return s.connector === 'rss'; }, function () { return true; }) +
      group('APIs', function (s) { return s.connector !== 'rss'; }, function (s) { return s.connector === 'guardian_api'; }) +
      '<div class="ww-field"><span>Window for the APIs</span>' +
      '<div class="ww-seg is-sm" role="radiogroup" aria-label="Days" data-seg="ndfetchdays">' + [[3, '3 days'], [7, '7 days'], [30, '30 days']].map(function (c) {
        return '<button type="button" role="radio" aria-checked="' + (c[0] === 7) + '" tabindex="' + (c[0] === 7 ? 0 : -1) + '" data-value="' + c[0] + '">' + c[1] + '</button>';
      }).join('') + '</div></div>' +
      '<div class="ww-nd-fetch-out" aria-live="polite"></div>' +
      '<div class="ww-form-actions"><button type="button" class="ww-btn is-ghost" data-action="close-sheet">Close</button><button type="submit" class="ww-btn is-primary">Fetch</button></div></form>';
    var days = 7;
    W.App.segHandlers.ndfetchdays = function (v) { days = +v; };
    W.Sheet.custom(html, function (body) {
      var form = W.$('form', body), out = W.$('.ww-nd-fetch-out', body);
      form.addEventListener('submit', function (e) {
        e.preventDefault();
        var ids = W.$$('input[type=checkbox]:checked', form).map(function (c) { return c.value; });
        if (!ids.length) { out.innerHTML = '<p class="ww-form-error">Pick at least one source.</p>'; return; }
        var btn = W.$('button[type=submit]', form);
        btn.disabled = true;
        out.innerHTML = '<p class="ww-empty ww-ex-busy"><i></i>Fetching from ' + W.plural(ids.length, 'source') + '\u2026 this can take a minute.</p>';
        W.App.transport.request('news-fetch', { ids: ids, days: days }).then(function (r) {
          btn.disabled = false;
          var st = W.rows(r.status);
          out.innerHTML = '<ul class="ww-nd-status">' + st.map(function (x) {
            var src = d.sources.filter(function (s) { return s.id === x.id; })[0];
            return '<li class="is-' + (x.ok ? 'ok' : 'fail') + '"><b>' + W.esc(src ? src.name : x.id) + '</b> ' + W.esc(x.message) + '</li>';
          }).join('') + '</ul>';
          if (r.news) { N.data = normalise(r.news); N.limit = 12; render(); }
          W.toast('News desk updated');
        }, function (err) { btn.disabled = false; out.innerHTML = '<p class="ww-form-error">' + W.esc(err.message) + '</p>'; });
      });
    });
  }

  // ------------------------------------------------------------------ wiring
  function init(api) {
    W = api;
    if (!W.App.data.news) return;
    N.data = normalise(W.App.data.news);
    if (N.data.oneOutlet) { N.bars = 'frame'; W.setSeg('ndbars', 'frame'); }   // one outlet: its framing says more than its owner
    var root = W.App.root, h = W.readHash();
    if (h.ns && N.byId[h.ns] && !inCharts(N.byId[h.ns])) N.outside = true;
    W.App.segHandlers.ndsort = function (v) { N.sort = v; N.limit = 12; renderGrid(); };
    W.App.segHandlers.ndbars = function (v) { N.bars = v; renderGrid(); };
    W.App.actions['news-more'] = function () { N.limit += 12; renderGrid(); };
    W.App.actions['news-sources'] = sourcesSheet;
    W.App.actions['news-fetch'] = fetchSheet;
    W.App.actions['news-open'] = function (el) { var id = el.getAttribute('data-story'); if (!openStory(id)) W.toast('This story is not on the desk'); };
    W.App.actions['news-to-lab'] = function (el) {
      var id = el.getAttribute('data-ev');
      W.Sheet.close();
      if (window.WWEvents && window.WWEvents.open(id)) W.scrollToEl(document.getElementById('events'));
    };
    W.App.actions['news-test'] = function (el) {
      var s = N.byId[el.getAttribute('data-story')];
      if (!s || !window.WWEvents) return;
      window.WWEvents.test({ name: s.label + ': ' + s.title.slice(0, 60), start: s.start, end: s.end, category: s.category,
                             places: s.placeList.length ? s.placeList.join(' ') : 'ALL', description: 'From the news desk', source: 'News desk' });
    };
    root.addEventListener('click', function (e) {
      var c = e.target.closest('[data-nd-cat]');
      if (c) { N.cat = c.getAttribute('data-nd-cat'); N.limit = 12; renderCats(); renderGrid(); return; }
      if (e.target.closest('[data-nd-outside]')) { N.outside = !N.outside; N.limit = 12; renderCats(); renderGrid(); return; }
      var st = e.target.closest('[data-nd-story]');
      if (st && root.contains(st) && !e.target.closest('a, button')) openStory(st.getAttribute('data-nd-story'));
    });
    root.addEventListener('keydown', function (e) {
      var st = e.target.closest && e.target.closest('[data-nd-story]');
      if (st && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); openStory(st.getAttribute('data-nd-story')); }
    });
    var input = W.$('[data-search="news"]', root);
    if (input) input.addEventListener('input', W.debounce(function () { N.query = input.value.trim(); N.limit = 12; renderGrid(); }, 150));
    W.Lazy.register('news', render);
    if (h.ns && N.byId[h.ns]) setTimeout(function () { openStory(h.ns, { silent: true }); }, 0);
    window.WWNews = { desk: N, has: function (id) { return !!N.byId[id]; }, open: openStory, render: render,
                      replace: function (data) { N.data = normalise(data); N.limit = 12; render(); } };
  }

  window.WWModules = (window.WWModules || []).concat([{ name: 'news', init: init }]);
})();
