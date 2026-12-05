/* WorldWrapped stock markets (plugs into worldwrapped.js through window.WWModules).
 * Experiment 1: market crashes as events (the Events lab's results for the "Economy & markets"
 * category). Experiments 2-4: the indexes (R/stocks.R), when their data has been fetched: a table per
 * index, one index against its country's charts over time, and one dot per country. In Shiny, "Fetch
 * index data" downloads the closes and runs the experiments on the server.
 * Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to re-parse. */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var W, S = { data: null, pick: null };
  function $(s) { return W.$(s, W.App.root); }
  function flagOf(cc) { cc = String(cc || '').toUpperCase(); return /^[A-Z]{2}$/.test(cc) ? String.fromCodePoint(0x1F1E6 + cc.charCodeAt(0) - 65, 0x1F1E6 + cc.charCodeAt(1) - 65) : ''; }
  function cname(cc) { var m = W.App.meta.marketBy[cc]; return m ? m.name : cc; }
  function f2(x) { return W.num(x) ? x.toFixed(2) : '\u2013'; }
  function fp(p) { return !W.num(p) ? '\u2013' : p < 0.001 ? '< 0.001' : p.toFixed(3); }
  function metric(key) {
    var ms = W.App.data.events ? W.rows(W.App.data.events.metrics) : [];
    return ms.filter(function (m) { return m.key === key; })[0] || { key: key, label: key, up: 'higher', down: 'lower' };
  }

  // ------------------------------------------------------------------ experiment 1: shocks as events
  function renderShocks() {
    var box = $('[data-stocks-shocks]'), ev = W.App.data.events;
    if (!box) return;
    if (!ev) { box.innerHTML = '<p class="ww-empty">This build has no Events lab.</p>'; return; }
    var list = W.rows(ev.catalogue).filter(function (e) { return e.category === S.data.category; });
    if (!list.length) { box.innerHTML = '<p class="ww-empty">No market shocks in the catalogue.</p>'; return; }
    var clear = list.filter(function (e) { return e.verdict === 'clear'; }).length;
    box.innerHTML = '<p class="ww-you-stat">' + (clear ? W.plural(clear, 'shock') + ' of ' + list.length + ' came with a clear change in the charts.' :
      'None of the ' + list.length + ' market shocks came with a clear change in the charts of the places they hit.') + '</p>' +
      '<div class="ww-ev-list is-static">' + list.map(function (e) {
        var m = metric(e.metric), badge = e.verdict === 'clear' || e.verdict === 'weak' ?
          '<span class="ww-ev-badge is-' + e.verdict + '">' + W.esc(m.label) + ' ' + (e.effect > 0 ? '\u2191' : '\u2193') + '</span>' : '<span class="ww-ev-badge">no clear change</span>';
        return '<button type="button" class="ww-ev-row" data-action="stocks-open" data-ev="' + W.esc(e.id) + '"><i class="ww-ev-dot" style="--c:' + (ev.colours[e.category] || 'var(--ww-neutral)') + '"></i>' +
          '<span class="ww-ev-main"><b>' + W.esc(e.name) + '</b><span>' + W.esc(W.fmtDate(e.start)) + ' \u00b7 ' + W.esc(e.description || '') + '</span></span>' + badge + '</button>';
      }).join('') + '</div><p class="ww-note">Open one to see the evidence in the Events lab. A crash and a mood change in the same week is a coincidence in time, not proof.</p>';
  }

  // ------------------------------------------------------------------ experiments 2-4: the indexes
  function renderIndexes() {
    var box = $('[data-stocks-body]'), res = S.data.results, live = W.App.mode === 'shiny';
    if (!box) return;
    var reg = W.rows(S.data.registry);
    if (!res) {
      $('[data-stocks-title]').textContent = 'The index data is not in this build yet';
      box.innerHTML = '<p class="ww-you-stat">Daily closes of ' + reg.length + ' indexes are needed. They are not shipped with WorldWrapped: ' +
        (live ? 'fetch them now (about 20 seconds), or run <code>WorldWrapped::ww_indexes_fetch()</code> and rebuild.' : 'run <code>WorldWrapped::ww_indexes_fetch()</code> in R, then <code>Rscript tools/build.R --rebuild</code>, or fetch them in the Shiny app.') + '</p>' +
        '<div class="ww-chips is-left">' + reg.map(function (r) { return '<span class="ww-chip is-sm is-static">' + flagOf(r.country) + ' ' + W.esc(r.name) + '</span>'; }).join('') + '</div>' +
        '<div class="ww-nd-actions"><button type="button" class="ww-btn is-primary is-sm" data-action="stocks-fetch"' + (live ? '' : ' disabled title="Needs the Shiny app"') + '>Fetch index data</button></div>' +
        '<div class="ww-nd-fetch-out" data-stocks-out aria-live="polite"></div>';
      return;
    }
    var tab = W.rows(res.table);
    tab.sort(function (a, b) { return a.q_v - b.q_v || Math.abs(b.r_v) - Math.abs(a.r_v); });
    var hits = tab.filter(function (t) { return t.q_v <= 0.05 || t.q_e <= 0.05; });
    $('[data-stocks-title]').textContent = hits.length ? W.plural(hits.length, 'index', 'indexes') + ' moved with the charts\u2019 mood' : 'No index moved with the charts\u2019 mood';
    var rowsH = tab.map(function (t) {
      var sig = function (q) { return q <= 0.05 ? ' class="is-clear"' : q <= 0.1 ? ' class="is-weak"' : ''; };
      return '<tr data-stocks-pick="' + W.esc(t.id) + '"' + (S.pick === t.id ? ' aria-selected="true"' : '') + '><td><b>' + flagOf(t.country) + ' ' + W.esc(t.name) + '</b><span>' + W.esc(cname(t.country)) + ' \u00b7 ' + W.fmtInt(t.days) + ' trading days</span></td>' +
        '<td>' + (100 * t.total_return).toFixed(1) + '%</td><td>' + f2(t.r0) + '</td>' +
        '<td' + sig(t.q_v) + '>' + f2(t.r_v) + ' <small>lag ' + t.lag_v + ', q ' + fp(t.q_v) + '</small></td>' +
        '<td' + sig(t.q_e) + '>' + f2(t.r_e) + ' <small>lag ' + t.lag_e + ', q ' + fp(t.q_e) + '</small></td>' +
        '<td' + sig(t.q_bad) + '>' + (W.num(t.bad_diff) ? W.esc(metric(t.bad_metric).label) + ' ' + (t.bad_diff > 0 ? '+' : '\u2212') + Math.abs(t.bad_metric === 'tempo' ? t.bad_diff : 100 * t.bad_diff).toFixed(1) : '\u2013') + ' <small>q ' + fp(t.q_bad) + '</small></td></tr>';
    }).join('');
    var across = (res.across || []).map(function (a) {
      var lab = { total_return: 'return', volatility: 'volatility', happiness: 'happiness', energy: 'energy' };
      return '<li><b>' + lab[a.x] + ' vs ' + lab[a.y] + ':</b> r = ' + f2(a.r) + ' (p ' + fp(a.p) + '), Spearman ' + f2(a.rho) + ' (p ' + fp(a.p_rho) + '), ' + a.n + ' countries</li>';
    }).join('');
    box.innerHTML = '<div class="ww-nd-table ww-stocks-table"><table><thead><tr><th>Index</th><th>Return</th><th>Same day r</th><th>Happiness (best lag)</th><th>Energy (best lag)</th><th>Day after the worst days</th></tr></thead><tbody>' + rowsH + '</tbody></table></div>' +
      '<p class="ww-note">r: correlation of the daily return with the day-to-day change in the country\u2019s charts; lag in days (positive: the charts move after the market). ' +
      'q: p adjusted across the ' + tab.length + ' indexes. Blue: q \u2264 0.05; amber: q \u2264 0.10. Data to ' + W.esc(res.fetched) + '. Click an index to draw it.</p>' +
      '<div data-stocks-chart></div>' + (across ? '<p class="ww-label">Across countries</p><ul class="ww-you-list">' + across + '</ul>' : '');
    if (!S.pick && tab.length) S.pick = tab[0].id;
    renderChart();
  }
  function renderChart() {
    var box = $('[data-stocks-chart]'), res = S.data.results;
    if (!box || !res || !S.pick || !res.series[S.pick]) return;
    var s = res.series[S.pick], t = W.rows(res.table).filter(function (x) { return x.id === S.pick; })[0];
    var lv = [].concat(s.level), va = [].concat(s.valence), n = lv.length, W0 = 640, H = 200;
    var first = null; for (var i = 0; i < n; i++) if (W.num(lv[i])) { first = lv[i]; break; }
    var sm = va.map(function (v, i) { var a = 0, k = 0; for (var j = Math.max(0, i - 6); j <= i; j++) if (W.num(va[j])) { a += va[j]; k++; } return k >= 4 ? a / k : NaN; });
    var norm = function (arr) { var xs = arr.filter(W.num), lo = Math.min.apply(null, xs), hi = Math.max.apply(null, xs); return arr.map(function (v) { return W.num(v) ? (v - lo) / ((hi - lo) || 1) : NaN; }); };
    var a = norm(lv), b = norm(sm), X = function (i) { return 10 + i * (W0 - 20) / (n - 1); }, Y = function (v) { return 10 + (1 - v) * (H - 30); };
    var path = function (arr) { var d = '', on = false; arr.forEach(function (v, i) { if (W.num(v)) { d += (on ? 'L' : 'M') + X(i).toFixed(1) + ',' + Y(v).toFixed(1); on = true; } }); return d; };
    box.innerHTML = '<p class="ww-label">' + flagOf(t.country) + ' ' + W.esc(t.name) + ' and ' + W.esc(cname(t.country)) + '\u2019s chart happiness (7-day mean), both scaled to their own range</p>' +
      '<svg class="ww-you-mood" viewBox="0 0 ' + W0 + ' ' + H + '" role="img" aria-label="The index and the charts\u2019 happiness over time"><path d="' + path(a) + '" class="ww-you-ref"/><path d="' + path(b) + '" class="ww-you-line"/>' +
      '<text x="10" y="' + (H - 2) + '" class="ww-axis">' + W.esc(res.start) + '</text></svg>' +
      '<div class="ww-legend is-inline"><span><i style="--c:var(--ww-good)"></i>' + W.esc(t.name) + ' close (' + (100 * t.total_return).toFixed(1) + '% over the period)</span><span><i style="--c:var(--ww-accent)"></i>Chart happiness</span></div>';
  }

  function render() { renderShocks(); renderIndexes(); }
  function fetchIndexes() {
    if (W.App.mode !== 'shiny') return;
    var out = $('[data-stocks-out]');
    if (out) out.innerHTML = '<p class="ww-empty ww-ex-busy"><i></i>Downloading the indexes and running the experiments\u2026</p>';
    W.App.transport.request('stocks-fetch', {}).then(function (r) {
      S.data = r.stocks; render();
      var st = W.rows(r.status), bad = st.filter(function (x) { return !x.ok; });
      var o2 = $('[data-stocks-out]');
      if (o2) o2.innerHTML = '<ul class="ww-nd-status">' + st.map(function (x) { return '<li class="is-' + (x.ok ? 'ok' : 'fail') + '"><b>' + W.esc(x.id) + '</b> ' + W.esc(x.message) + '</li>'; }).join('') + '</ul>';
      W.toast(bad.length === st.length ? 'No index could be downloaded' : 'Index data fetched');
    }, function (e) { if (out) out.innerHTML = '<p class="ww-form-error">' + W.esc(e.message) + '</p>'; });
  }

  function init(api) {
    W = api;
    if (!W.App.data.stocks) return;
    S.data = W.App.data.stocks;
    W.App.actions['stocks-fetch'] = fetchIndexes;
    W.App.actions['stocks-open'] = function (el) {
      var id = el.getAttribute('data-ev');
      if (window.WWEvents && window.WWEvents.open(id)) W.scrollToEl(document.getElementById('events'));
    };
    W.App.root.addEventListener('click', function (e) {
      var tr = e.target.closest && e.target.closest('[data-stocks-pick]');
      if (tr) { S.pick = tr.getAttribute('data-stocks-pick'); W.$$('[data-stocks-pick]', W.App.root).forEach(function (r) { r.setAttribute('aria-selected', r === tr ? 'true' : 'false'); }); renderChart(); }
    });
    W.Lazy.register('stocks', render);
    window.WWStocks = { state: S, render: render };
  }

  window.WWModules = (window.WWModules || []).concat([{ name: 'stocks', init: init }]);
})();
