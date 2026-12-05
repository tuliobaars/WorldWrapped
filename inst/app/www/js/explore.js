/* WorldWrapped Explore: exploratory analysis with your own timestamped data (plugs into worldwrapped.js).
 * 1. Read a file (drop, choose, paste or an example) and check it with eda-engine.js (the rules come from
 *    R). In Shiny the raw bytes are then checked again by the server (R/eda.R), which has the last word.
 * 2. Compare it with the charts: over time (lagged correlation), on your top days (eight measures), or
 *    across countries (one dot per country).
 * Nothing from the file is ever evaluated; every string from it is escaped before it reaches the page.
 * Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to re-parse. */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var W, E, X = {
    check: null, source: null, name: '', dayfirst: 'day', busy: false, cache: {},
    opts: { variable: null, agg: 'mean', mode: 'time', metric: 'valence', markets: 'all', from: null, to: null,
            transform: 'change', smooth: 0, lag: 7, q: 0.1 },
    result: null, seq: 0
  };

  function $(s) { return W.$(s, W.App.root); }
  function eda() { return W.App.data.eda; }
  function metrics() { return W.rows(W.App.data.events.metrics); }
  function metric(key) { return metrics().filter(function (m) { return m.key === key; })[0] || { key: key, label: key, up: 'higher', down: 'lower' }; }
  function fmtNum(v) {
    if (!W.num(v)) return '\u2013';
    var a = Math.abs(v);
    return a >= 1e4 ? W.fmtInt(v) : a >= 100 ? v.toFixed(0) : a >= 10 ? v.toFixed(1) : a >= 1 ? v.toFixed(2) : v.toPrecision(2);
  }
  function fmtP(p) { return !W.num(p) ? '\u2013' : p < 0.001 ? '< 0.001' : p.toFixed(3); }
  function delta(key, v) { if (!W.num(v)) return '\u2013'; var s = v > 0 ? '+' : '\u2212'; return key === 'tempo' ? s + Math.abs(v).toFixed(1) + ' BPM' : s + Math.abs(v * 100).toFixed(1) + ' pts'; }
  function level(key, v) { return !W.num(v) ? '\u2013' : key === 'tempo' ? v.toFixed(1) + ' BPM' : (100 * v).toFixed(1) + '%'; }
  function verdictOf(p) { return !W.num(p) ? 'none' : p <= 0.05 ? 'clear' : p <= 0.1 ? 'weak' : 'none'; }

  // ------------------------------------------------------------------ reading and checking
  function toB64(bytes) {
    var s = '', chunk = 0x8000;
    for (var i = 0; i < bytes.length; i += chunk) s += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
    return btoa(s);
  }
  function markets() { return W.App.meta.markets.filter(function (m) { return m.code !== 'GLOBAL'; }); }
  function isJson(name) { var e = String(name).replace(/^.*\./, '').toLowerCase(); return [].concat(eda().rules.json.extensions).indexOf(e) >= 0; }
  function maxBytes(name) { var L = eda().rules.limits; return isJson(name) ? L.json_bytes : L.bytes; }
  function uploadId() { var s = ''; for (var i = 0; i < 24; i++) s += 'abcdefghijklmnopqrstuvwxyz0123456789'.charAt(Math.floor(Math.random() * 36)); return s; }
  // Shiny: the bytes go to the server in pieces of about 1 MB (base64), then the server checks the whole
  // file. The transport is called directly, so the request cache never holds file contents.
  function serverCheck(bytes, name) {
    var b64 = toB64(bytes), CH = 1000000, n = Math.max(1, Math.ceil(b64.length / CH)), T = W.App.transport;
    if (n === 1) return T.request('eda-validate', { name: name, b64: b64, dayfirst: X.dayfirst });
    var id = uploadId(), i = 0;
    var next = function () {
      if (i >= n) return T.request('eda-validate', { name: name, upload: id, dayfirst: X.dayfirst });
      var k = i++;
      busy(true, 'Sending ' + name + ' to the server (' + Math.round(100 * k / n) + '%)\u2026');
      return T.request('eda-chunk', { upload: id, i: k + 1, n: n, b64: b64.slice(k * CH, (k + 1) * CH) }).then(next);
    };
    return next();
  }

  function accept(bytes, name) {
    var ed = eda(), lim = maxBytes(name);
    X.name = name;
    X.check = null; X.result = null; X.cache = {};
    $('[data-ex-work]').hidden = true;
    if (bytes.length > lim) {
      report({ ok: false, checks: [{ id: 'size', level: 'fail', group: 'security', label: 'Size', detail: 'The file is ' + (bytes.length / 1e6).toFixed(1) + ' MB; the limit is ' + Math.round(lim / 1e6) + ' MB.' }] }, 'browser');
      return;
    }
    busy(true, 'Checking ' + name + '\u2026');
    setTimeout(function () {               // let the page paint "Checking" first
      var opts = { first: ed.first, last: ed.last, today: new Date().toISOString().slice(0, 10), dayfirst: X.dayfirst === 'month' ? false : null, markets: markets() };
      var res;
      try { res = E.validate(bytes, name, ed.rules, opts); } catch (e) { res = { ok: false, checks: [{ id: 'structure', level: 'fail', group: 'format', label: 'Structure', detail: 'The file could not be read (' + e.message + ').' }] }; }
      if (!res.ok || W.App.mode !== 'shiny') { busy(false); report(res, 'browser'); if (res.ok) ready(res); return; }
      busy(true, 'Checking again on the server\u2026');
      serverCheck(bytes, name).then(function (srv) {
        busy(false);
        srv.data = srv.data ? { day: [].concat(srv.data.day), place: [].concat(srv.data.place), values: fromServer(srv.data.values) } : null;
        if (srv.summary) { srv.summary.markets = [].concat(srv.summary.markets || []); }
        if (srv.columns) { srv.columns.numeric = [].concat(srv.columns.numeric); srv.columns.ignored = [].concat(srv.columns.ignored || []); }
        srv.checks = W.rows(srv.checks);
        report(srv, 'server');
        if (srv.ok) ready(srv);
      }, function (e) { busy(false); report({ ok: false, checks: [{ id: 'server', level: 'fail', group: 'security', label: 'Server check', detail: 'The server could not check the file: ' + e.message }] }, 'server'); });
    }, 30);
  }
  function fromServer(vals) {
    var out = {};
    Object.keys(vals || {}).forEach(function (k) { out[k] = [].concat(vals[k]).map(function (v) { return v === null ? NaN : v; }); });
    return out;
  }
  function busy(on, msg) {
    X.busy = on;
    var box = $('[data-ex-report]');
    if (on) { $('[data-ex-report-title]').textContent = 'Checking'; box.innerHTML = '<p class="ww-empty ww-ex-busy"><i></i>' + W.esc(msg) + '</p>'; }
  }

  var GROUPS = [['security', 'Security'], ['format', 'Format'], ['consistency', 'Consistency']];
  var ALL_CHECKS = { security: ['file-type', 'signature', 'binary', 'encoding', 'json', 'size', 'markup', 'code', 'payload', 'formula'],
                     format: ['structure', 'personal', 'time', 'values'], consistency: ['places', 'duplicates', 'coverage', 'future', 'missing', 'constant'] };
  function report(res, source) {
    X.check = res; X.source = source;
    var box = $('[data-ex-report]'), fails = res.checks.filter(function (c) { return c.level === 'fail'; });
    var warns = res.checks.filter(function (c) { return c.level === 'warn'; }).length;
    var security = fails.some(function (c) { return c.group === 'security'; });
    $('[data-ex-report-title]').textContent = res.ok ? (warns ? 'Ready, with ' + warns + ' note' + (warns > 1 ? 's' : '') : 'Ready') : security ? 'Refused' : 'Cannot be used yet';
    var seen = {};
    res.checks.forEach(function (c) { seen[c.id] = true; });
    var html = '<p class="ww-ex-file"><b>' + W.esc(X.name) + '</b> \u00b7 ' + (source === 'server' ? 'checked in your browser, then again by the server (R)' : 'checked in your browser') + '</p>';
    if (!res.ok) html += '<div class="ww-ex-stop' + (security ? ' is-security' : '') + '"><b>' + (security ? 'This file was refused for safety.' : 'This file needs a fix.') + '</b> ' + W.esc(fails[0].detail) + '</div>';
    html += GROUPS.map(function (g) {
      var rows = res.checks.filter(function (c) { return c.group === g[0]; });
      var skipped = ALL_CHECKS[g[0]].filter(function (id) { return !seen[id] && (id !== 'json' || isJson(X.name)); });
      return '<div class="ww-ex-group"><p class="ww-label">' + g[1] + '</p><ul class="ww-ex-checks">' + rows.map(function (c) {
        return '<li class="is-' + c.level + '"><i aria-hidden="true">' + (c.level === 'pass' ? '\u2713' : c.level === 'warn' ? '!' : '\u2715') + '</i><span><b>' + W.esc(c.label) + '</b>' +
          (c.detail ? ' <span>' + W.esc(c.detail) + '</span>' : '') + '</span><em class="ww-visually-hidden">' + c.level + '</em></li>';
      }).join('') + (skipped.length && !res.ok ? '<li class="is-skip"><i aria-hidden="true">\u2013</i><span>' + skipped.length + ' check' + (skipped.length > 1 ? 's' : '') + ' not run</span></li>' : '') + '</ul></div>';
    }).join('');
    if (res.ok) html += preview(res);
    box.innerHTML = html;
  }
  function preview(res) {
    var d = res.data, cols = res.columns.numeric.slice(0, 4), n = Math.min(6, d.day.length);
    var head = '<tr><th>day</th>' + (res.columns.place ? '<th>place</th>' : '') + cols.map(function (c) { return '<th>' + W.esc(c) + '</th>'; }).join('') + '</tr>';
    var body = '';
    for (var i = 0; i < n; i++) {
      body += '<tr><td>' + W.esc(d.day[i]) + '</td>' + (res.columns.place ? '<td>' + W.esc(d.place[i]) + '</td>' : '') +
        cols.map(function (c) { return '<td>' + fmtNum(d.values[c][i]) + '</td>'; }).join('') + '</tr>';
    }
    var s = res.summary;
    return '<p class="ww-ex-summary">' + (s.format ? '<span class="ww-ex-format">' + W.esc(s.format) + '</span> ' : '') + W.fmtInt(s.rows) + ' rows \u00b7 ' + W.fmtInt(s.days) + ' days (' + W.esc(s.first) + ' to ' + W.esc(s.last) + ')' +
      (s.markets.length ? ' \u00b7 ' + s.markets.length + (s.markets.length > 1 ? ' countries' : ' country') : ' \u00b7 worldwide') + '</p>' +
      '<div class="ww-ex-table"><table><thead>' + head + '</thead><tbody>' + body + '</tbody></table></div>';
  }

  // ------------------------------------------------------------------ examples (they go through the same checks)
  function exampleNews() {
    var n = eda().news;
    if (!n) return null;
    var labels = Object.keys(n.topics), start = E.dayNumber(n.start);
    var lines = ['date,' + labels.join(',')];
    for (var i = 0; i < n.days; i++) lines.push(E.isoDay(start + i) + ',' + labels.map(function (l) { return n.topics[l][i]; }).join(','));
    return lines.join('\n') + '\n';
  }
  function daylight(lat, doy) {
    var theta = 0.2163108 + 2 * Math.atan(0.9671396 * Math.tan(0.0086 * (doy - 186)));
    var phi = Math.asin(0.39795 * Math.cos(theta));
    var arg = (Math.sin(0.8333 * Math.PI / 180) + Math.sin(lat * Math.PI / 180) * Math.sin(phi)) / (Math.cos(lat * Math.PI / 180) * Math.cos(phi));
    return 24 - (24 / Math.PI) * Math.acos(Math.min(1, Math.max(-1, arg)));
  }
  function exampleDaylight() {
    var ed = eda(), lat = ed.latitudes, f = E.dayNumber(ed.first), l = E.dayNumber(ed.last), lines = ['date,country,daylight_hours'];
    for (var d = f; d <= l; d++) {
      var iso = E.isoDay(d), y = +iso.slice(0, 4), doy = d - E.dayNumber(y + '-01-01') + 1;
      Object.keys(lat).forEach(function (c) { lines.push(iso + ',' + c + ',' + daylight(lat[c], doy).toFixed(2)); });
    }
    return lines.join('\n') + '\n';
  }

  // A synthetic Spotify extended streaming history (the shape of Streaming_History_Audio_*.json): about
  // nine plays a day over the charts' last year, in Brazil with two trips (Portugal, Japan), made up by a
  // seeded generator. It goes through the JSON checks like any upload; its personal fields are left out.
  function exampleSpotify() {
    var ed = eda(), seed = 20240917;
    var rnd = function () { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };
    var songs = [['Espresso', 'Sabrina Carpenter', 175459], ['Birds of a Feather', 'Billie Eilish', 210373], ['APT.', 'ROSE, Bruno Mars', 169917],
                 ['Die With A Smile', 'Lady Gaga, Bruno Mars', 251667], ['Timeless', 'The Weeknd', 256000], ['Luther', 'Kendrick Lamar, SZA', 177598],
                 ['DtMF', 'Bad Bunny', 237240], ['Good Luck, Babe!', 'Chappell Roan', 218423]];
    var l = E.dayNumber(ed.last), f = Math.max(E.dayNumber(ed.first), l - 364), recs = [], pad = function (n) { return (n < 10 ? '0' : '') + n; };
    for (var d = f; d <= l; d++) {
      var iso = E.isoDay(d), wd = (d + 4) % 7, n = Math.floor(rnd() * (wd === 0 || wd === 6 ? 16 : 10));
      var cc = d - f >= 120 && d - f < 134 ? 'PT' : d - f >= 250 && d - f < 260 ? 'JP' : 'BR';
      for (var k = 0; k < n; k++) {
        var s = songs[Math.floor(rnd() * songs.length)], full = rnd() > 0.25, secs = 25200 + Math.floor(rnd() * 61200);
        recs.push('{"ts":"' + iso + 'T' + pad(Math.floor(secs / 3600)) + ':' + pad(Math.floor(secs / 60) % 60) + ':' + pad(secs % 60) + 'Z",' +
          '"username":"example","platform":"android","ms_played":' + (full ? s[2] : 4000 + Math.floor(rnd() * 56000)) + ',"conn_country":"' + cc + '",' +
          '"ip_addr":"192.0.2.' + (1 + k) + '","master_metadata_track_name":' + JSON.stringify(s[0]) + ',"master_metadata_album_artist_name":' + JSON.stringify(s[1]) + ',' +
          '"reason_end":"' + (full ? 'trackdone' : 'fwdbtn') + '","shuffle":' + (rnd() < 0.3) + ',"skipped":' + !full + ',"offline":false,"incognito_mode":false}');
      }
    }
    return '[\n' + recs.join(',\n') + '\n]\n';
  }

  // ------------------------------------------------------------------ the comparison
  function ready(res) {
    var o = X.opts, s = res.summary;
    o.variable = res.columns.numeric[0];
    if (X.name === 'guardian-coverage.csv' && res.columns.numeric.indexOf('Heatwaves') >= 0) o.variable = 'Heatwaves';
    // listening histories: minutes listened per day
    if (res.columns.numeric.indexOf('minutes_played') >= 0) { o.variable = 'minutes_played'; o.agg = 'sum'; }
    o.from = s.first > eda().first ? s.first : eda().first;
    o.to = s.last < eda().last ? s.last : eda().last;
    o.markets = 'all';
    if (o.mode === 'markets' && s.markets.length < 5) o.mode = 'time';
    if (X.name === 'daylight.csv') { o.mode = 'markets'; o.metric = 'valence'; }
    $('[data-ex-work]').hidden = false;
    controls();
    run();
  }

  function seg(name, choices, value, label) {
    return '<div class="ww-seg is-sm" role="radiogroup" aria-label="' + W.esc(label) + '" data-seg="' + name + '">' + choices.map(function (c) {
      var on = String(c[0]) === String(value);
      return '<button type="button" role="radio" aria-checked="' + on + '" tabindex="' + (on ? 0 : -1) + '" data-value="' + W.esc(c[0]) + '"' + (c[2] ? ' disabled' : '') + '>' + W.esc(c[1]) + '</button>';
    }).join('') + '</div>';
  }
  function field(label, html, cls) { return '<div class="ww-ex-field' + (cls ? ' ' + cls : '') + '"><span class="ww-label">' + label + '</span>' + html + '</div>'; }
  function controls() {
    var res = X.check, o = X.opts, per = res.summary.markets.length;
    var ms = markets().slice().sort(function (a, b) { return a.name < b.name ? -1 : 1; });
    var regions = W.App.meta.regions.filter(function (r) { return ms.some(function (m) { return m.region === r; }); });
    var opt = function (v, t, sel) { return '<option value="' + W.esc(v) + '"' + (sel ? ' selected' : '') + '>' + W.esc(t) + '</option>'; };
    var vars = res.columns.numeric.map(function (c) { return opt(c, c, c === o.variable); }).join('');
    var mopts = opt('all', per ? 'The ' + per + (per > 1 ? ' countries' : ' country') + ' in your data' : 'Every country', o.markets === 'all') +
      '<optgroup label="Regions">' + regions.map(function (r) { return opt('region:' + r, r, o.markets === 'region:' + r); }).join('') + '</optgroup>' +
      '<optgroup label="One country">' + ms.map(function (m) { return opt(m.code, m.name, o.markets === m.code); }).join('') + '</optgroup>';
    var met = metrics().map(function (m) { return opt(m.key, m.label, m.key === o.metric); }).join('');
    var ed = eda();
    $('[data-ex-controls]').innerHTML =
      '<div class="ww-ex-row">' +
      field('Analysis', seg('exmode', [['time', 'Over time'], ['top', 'Your top days'], ['markets', 'Across countries', per < 5]], o.mode, 'Analysis')) +
      '</div><div class="ww-ex-row">' +
      field('Your variable', '<label class="ww-select"><select data-ex-opt="variable" aria-label="Your variable">' + vars + '</select></label>') +
      field('Per day', seg('exagg', [['mean', 'Mean'], ['sum', 'Sum'], ['max', 'Max'], ['min', 'Min'], ['count', 'Count']], o.agg, 'Per day')) +
      field('Chart measure', '<label class="ww-select"><select data-ex-opt="metric" aria-label="Chart measure">' + met + '</select></label>', 'is-metric') +
      field('Countries', '<label class="ww-select"><select data-ex-opt="markets" aria-label="Countries">' + mopts + '</select></label>') +
      field('Window', '<span class="ww-ex-dates"><input type="date" aria-label="From" data-ex-opt="from" min="' + ed.first + '" max="' + ed.last + '" value="' + o.from + '">' +
        '<span>to</span><input type="date" aria-label="To" data-ex-opt="to" min="' + ed.first + '" max="' + ed.last + '" value="' + o.to + '"></span>') +
      '</div><div class="ww-ex-row is-time">' +
      field('Compare', seg('extransform', [['change', 'Day-to-day changes'], ['weekly', 'Without the weekly pattern'], ['level', 'Levels']], o.transform, 'Transform')) +
      field('Smoothing', seg('exsmooth', [[0, 'None'], [7, '7-day mean']], o.smooth, 'Smoothing')) +
      field('Lags to try', seg('exlag', [[0, 'None'], [7, '\u00b17 days'], [14, '\u00b114'], [28, '\u00b128']], o.lag, 'Lags')) +
      '</div><div class="ww-ex-row is-top">' +
      field('Your top days', seg('exq', [[0.1, 'Top 10%'], [0.25, 'Top 25%'], [0.5, 'Top half']], o.q, 'Top share')) +
      field('Smoothing', seg('exsmooth2', [[0, 'None'], [7, '7-day mean']], o.smooth, 'Smoothing')) +
      '</div>';
    modeRows();
  }
  function modeRows() {
    var m = X.opts.mode, box = $('[data-ex-controls]');
    W.$$('.ww-ex-row.is-time', box).forEach(function (r) { r.hidden = m !== 'time'; });
    W.$$('.ww-ex-row.is-top', box).forEach(function (r) { r.hidden = m !== 'top'; });
    W.$$('.ww-ex-field.is-metric', box).forEach(function (r) { r.hidden = m === 'top'; });
  }

  function marketList(panel) {
    var o = X.opts, have = X.check.summary.markets.filter(function (c) { return panel.codes.indexOf(c) >= 0; });
    if (o.markets === 'all') return have.length ? have : panel.codes.slice();
    if (o.markets.indexOf('region:') === 0) {
      var r = o.markets.slice(7), inR = panel.codes.filter(function (c) { var m = W.App.meta.marketBy[c]; return m && m.region === r; });
      var both = inR.filter(function (c) { return have.indexOf(c) >= 0; });
      return have.length && both.length ? both : inR;
    }
    return [o.markets];
  }

  var run = function () {
    if (!X.check || !X.check.ok) return;
    var ticket = ++X.seq, box = $('[data-ex-result]');
    box.classList.add('is-loading');
    W.panel().then(function (panel) {
      if (ticket !== X.seq) return;
      var o = X.opts, key = o.variable + '|' + o.agg;
      var dl = X.cache[key] || (X.cache[key] = E.daily(X.check.data, o.variable, o.agg, panel));
      var a = Math.max(1, E.dayNumber(o.from) - E.dayNumber(E.isoDay(panel.start / 864e5)) + 1);
      var b = Math.min(panel.days, E.dayNumber(o.to) - E.dayNumber(E.isoDay(panel.start / 864e5)) + 1);
      var ms = marketList(panel), res, err = null;
      try {
        if (b - a + 1 < 28) throw new Error('pick a window of at least four weeks');
        if (o.mode === 'time') {
          var pr = E.pair(dl, panel, o.metric, ms);
          var x = E.prep(pr.x, a, b, o.smooth, o.transform), y = E.prep(pr.y, a, b, o.smooth, o.transform);
          res = { mode: 'time', pair: pr, x: x, y: y, a: a, b: b, stat: E.lagcor(x, y, a, b, o.lag) };
        } else if (o.mode === 'top') {
          var ys = {}, base = null;
          metrics().forEach(function (m) { var p2 = E.pair(dl, panel, m.key, ms); ys[m.key] = p2.y; base = base || p2; });
          var xx = E.prep(base.x, a, b, o.smooth, 'level');
          res = { mode: 'top', pair: base, x: xx, ys: ys, a: a, b: b, stat: E.highlow(xx, ys, a, b, o.q) };
        } else {
          res = { mode: 'markets', a: a, b: b, stat: E.markets(dl, panel, o.metric, a, b, ms) };
        }
      } catch (e2) { err = e2; }
      box.classList.remove('is-loading');
      if (err) { box.innerHTML = '<article class="ww-card"><p class="ww-empty">' + W.esc(err.message.charAt(0).toUpperCase() + err.message.slice(1)) + '.</p></article>'; return; }
      res.panel = panel; res.markets = ms;
      X.result = res;
      render(res);
    }, function (e) { box.classList.remove('is-loading'); box.innerHTML = '<p class="ww-empty">The chart panel could not be loaded (' + W.esc(e.message) + ').</p>'; });
  };
  var runSoon = null;

  // ------------------------------------------------------------------ results
  function whereText(res) {
    var o = X.opts, n = res.markets.length;
    if (o.markets.indexOf('region:') === 0) return o.markets.slice(7);
    if (o.markets !== 'all') return W.marketName(o.markets);
    return n === res.panel.codes.length ? 'all countries' : n + ' countries';
  }
  function box(kind, eyebrow, big, sub, note) {
    return '<div class="ww-verdict-box ww-ex-verdict' + (kind === 'none' ? ' is-neutral' : kind === 'weak' ? ' is-weak' : '') + '">' +
      '<p class="ww-verdict-vs"><b>' + (kind === 'clear' ? 'Clear link' : kind === 'weak' ? 'Weak signal' : 'No clear link') + '</b> \u00b7 ' + W.esc(eyebrow) + '</p>' +
      '<p class="ww-verdict-big">' + W.esc(big) + '</p><p class="ww-ev-sub">' + W.esc(sub) + '</p>' + (note ? '<p class="ww-note">' + W.esc(note) + '</p>' : '') + '</div>';
  }
  function stats(items) { return '<div class="ww-ex-stats">' + items.map(function (i) { return '<div><b>' + W.esc(i[0]) + '</b><span>' + W.esc(i[1]) + '</span></div>'; }).join('') + '</div>'; }
  function card(label, title, body) { return '<article class="ww-card"><div class="ww-card-head"><div><p class="ww-label">' + label + '</p><h3 class="ww-card-title">' + title + '</h3></div></div>' + body + '</article>'; }

  function render(res) {
    var o = X.opts, v = W.esc(o.variable), out = '', st = res.stat;
    var dl = '<button type="button" class="ww-btn is-ghost is-sm" data-action="ex-download">Download the aligned data (CSV)</button>';
    if (res.mode === 'time') {
      var m = metric(o.metric), kind = verdictOf(st.p), k = Math.max(0, Math.round(st.p * (st.n_shifts + 1) - 1));
      var lagText = st.lag === 0 ? 'on the same day' : st.lag > 0 ? 'with the charts ' + W.plural(st.lag, 'day') + ' later' : 'with the charts ' + W.plural(-st.lag, 'day') + ' earlier';
      var dir = st.r_best > 0 ? 'moved together' : 'moved in opposite directions';
      var what = o.transform === 'change' ? 'day-to-day changes' : o.transform === 'weekly' ? 'values without the weekly pattern' : 'levels';
      var q = '\u201c' + o.variable + '\u201d';
      var big = kind === 'clear' ? q + ' and the charts\u2019 ' + m.label.toLowerCase() + ' ' + dir + ', ' + lagText + '.' :
        kind === 'weak' ? 'A weak link: ' + q + ' and the charts\u2019 ' + m.label.toLowerCase() + ' ' + dir + ', ' + lagText + '.' :
        'No clear link between ' + q + ' and the charts\u2019 ' + m.label.toLowerCase() + '.';
      var sub = 'r = ' + st.r_best.toFixed(2) + ' (Spearman ' + (W.num(st.spearman) ? st.spearman.toFixed(2) : '\u2013') + ') on ' + what + (o.smooth ? ', 7-day means' : '') +
        ', over ' + W.fmtInt(st.n) + ' days. ' + (k === 0 ? 'None of the ' : k + ' of ') + st.n_shifts + ' copies of your data shifted by whole weeks matched it' +
        (st.lags.length > 1 ? ' at their best lag' : '') + ' (p = ' + fmtP(st.p) + ').';
      var note = (o.transform === 'level' ? 'Levels share trends and seasons, which make unrelated series correlate (the test is also a little less strict on levels): compare with day-to-day changes. ' : '') + 'A correlation is not a cause.';
      out += box(kind, whereText(res) + (res.pair.matched ? ', country by country' : ', against your worldwide series'), big, sub, note);
      out += stats([[st.r_best.toFixed(2), 'correlation at the best lag'], [(st.lag > 0 ? '+' : '') + st.lag + ' d', 'best lag (charts after your data)'],
                    [W.fmtInt(st.n), 'days compared'], [fmtP(st.p), 'p, against shifted copies']]);
      out += '<div class="ww-ev-stack">' + card('Standardised, best lag applied, 7-day average for display', '\u201c' + v + '\u201d and the charts\u2019 ' + W.esc(m.label.toLowerCase()), '<div class="ww-chart is-ex" data-ex-chart="lines" role="img"></div><div class="ww-legend is-inline"><span><i style="--c:var(--ww-accent)"></i>' + v + '</span><span><i style="--c:var(--ww-compare)"></i>Charts: ' + W.esc(m.label) + '</span></div>') +
        (st.lags.length > 1 ? card('Correlation at each lag', 'When the link is strongest', '<div class="ww-chart is-lags" data-ex-chart="lags" role="img"></div><p class="ww-note">Positive lags: the charts move after your data. The highlighted bar is the best lag.</p>') : '') + '</div>';
    } else if (res.mode === 'top') {
      var best = null;
      metrics().forEach(function (mm) { var z = Math.abs(st.z[mm.key]); if (W.num(z) && (!best || z > Math.abs(st.z[best.key]))) best = mm; });
      var kind2 = verdictOf(st.p_family), d = st.diff[best.key], pct = Math.round(o.q * 100);
      var moved = best.key === 'debuts' ? (d > 0 ? 'took in more new songs' : 'took in fewer new songs') : 'were ' + (d > 0 ? best.up : best.down);
      var q2 = '\u201c' + o.variable + '\u201d';
      var big2 = kind2 === 'clear' ? 'On the top ' + pct + '% days of ' + q2 + ', the charts ' + moved + '.' :
        kind2 === 'weak' ? 'A weak signal: on the top ' + pct + '% days of ' + q2 + ', the charts ' + moved + '.' :
        'No clear difference on the top ' + pct + '% days of ' + q2 + '.';
      var k2 = Math.max(0, Math.round(st.p_family * (st.n_shifts + 1) - 1));
      var sub2 = best.label + ': ' + delta(best.key, d) + ' against the other days (' + st.high_days + ' top days, ' + o.variable + ' \u2265 ' + fmtNum(st.threshold) + '). ' +
        (k2 === 0 ? 'None of the ' : k2 + ' of ') + st.n_shifts + ' shifted copies of your data did as well on their strongest measure (p = ' + fmtP(st.p_family) + ', adjusted for eight measures).';
      out += box(kind2, whereText(res), big2, sub2, 'A coincidence in time is not proof of cause.');
      out += '<div class="ww-ev-stack">' + card('Eight measures, top days vs the others', 'The fingerprint', '<div class="ww-ev-fp">' + metrics().map(function (mm) {
        var z = st.z[mm.key], w = W.num(z) ? Math.min(Math.abs(z), 4) / 4 * 50 : 0;
        return '<div class="ww-fp-row"><span>' + W.esc(mm.label) + '</span><span class="ww-fp-track"><i style="left:' + (W.num(z) && z < 0 ? 50 - w : 50).toFixed(1) + '%;width:' + w.toFixed(1) + '%" class="' + (W.num(z) && Math.abs(z) >= 2 ? 'is-strong' : '') + '"></i></span><b>' + delta(mm.key, st.diff[mm.key]) + '</b><small>p ' + (W.num(st.p[mm.key]) ? st.p[mm.key].toFixed(2) : '\u2013') + '</small></div>';
      }).join('') + '</div><p class="ww-note">Bars are z-scores against the shifted copies; the shaded band is \u00b12. Each p is unadjusted; the verdict uses the adjusted test.</p>') +
        card('Your series and its top days', 'Which days count as top days', '<div class="ww-chart is-ex" data-ex-chart="top" role="img"></div>') + '</div>';
    } else {
      var m3 = metric(o.metric), kind3 = verdictOf(st.p);
      var q3 = '\u201c' + o.variable + '\u201d';
      var big3 = kind3 === 'none' ? 'No clear link across countries between ' + q3 + ' and the charts\u2019 ' + m3.label.toLowerCase() + '.' :
        (kind3 === 'weak' ? 'A weak signal: countries' : 'Countries') + ' with more ' + q3 + ' had ' + (st.r > 0 ? m3.up : m3.down) + ' charts.';
      var sub3 = 'Pearson r = ' + st.r.toFixed(2) + ' across ' + st.n + ' countries (p = ' + fmtP(st.p) + '); Spearman ' + st.spearman.toFixed(2) + ' (p = ' + fmtP(st.p_spearman) + '). ' +
        'Each country is the average from ' + W.fmtDate(o.from) + ' to ' + W.fmtDate(o.to) + '.';
      out += box(kind3, st.n + ' countries, one dot each', big3, sub3, 'Countries differ in many ways at once (region, language, climate, age): a correlation across them is a lead, not a cause.');
      out += stats([[st.r.toFixed(2), 'Pearson r'], [fmtP(st.p), 'p (t-test)'], [st.spearman.toFixed(2), 'Spearman \u03c1'], [String(st.n), 'markets']]);
      out += card('One dot per country', W.esc(m3.label) + ' against ' + v, '<div class="ww-chart is-scatter-ex" data-ex-chart="scatter" role="img"></div>');
    }
    out += '<div class="ww-ex-actions">' + dl + '</div>';
    $('[data-ex-result]').innerHTML = out;
    draw();
  }

  function draw() {
    var res = X.result;
    if (!res) return;
    W.$$('[data-ex-chart]', W.App.root).forEach(function (el) {
      var sz = W.sizeOf(el, draw);
      if (!sz) return;
      var kind = el.getAttribute('data-ex-chart');
      el.innerHTML = kind === 'lines' ? chartLines(res, sz) : kind === 'lags' ? chartLags(res, sz) : kind === 'top' ? chartTop(res, sz) : chartScatter(res, sz);
    });
  }
  function z(arr, a, b) {
    var s = 0, n = 0, i; for (i = a; i <= b; i++) { var v = arr[i - 1]; if (v === v) { s += v; n++; } }
    var m = s / n, q = 0; for (i = a; i <= b; i++) { v = arr[i - 1]; if (v === v) q += (v - m) * (v - m); }
    var sd = Math.sqrt(q / Math.max(1, n - 1)) || 1, out = new Float64Array(arr.length).fill(NaN);
    for (i = a; i <= b; i++) { v = arr[i - 1]; if (v === v) out[i - 1] = (v - m) / sd; }
    return out;
  }
  function axisFrame(sz, lo, hi, L, T, B, fmt) {
    var s = '<g class="ww-grid">', ys = function (v) { return T + (1 - (v - lo) / (hi - lo)) * (sz.h - T - B); };
    for (var g = 0; g <= 3; g++) { var v = lo + (hi - lo) * g / 3; s += '<line x1="' + L + '" x2="' + (sz.w - 8) + '" y1="' + ys(v).toFixed(1) + '" y2="' + ys(v).toFixed(1) + '"/><text x="' + (L - 6) + '" y="' + (ys(v) + 4).toFixed(1) + '" text-anchor="end">' + fmt(v) + '</text>'; }
    return { svg: s + '</g>', ys: ys };
  }
  function linePath(arr, a, b, xs, ys, lo, hi) {
    var d = '', pen = false;
    for (var t = a; t <= b; t++) {
      var v = arr[t - 1];
      if (v === v) { if (lo != null) v = Math.min(hi, Math.max(lo, v)); d += (pen ? 'L' : 'M') + xs(t).toFixed(1) + ',' + ys(v).toFixed(1); pen = true; } else pen = false;
    }
    return d;
  }
  function dateTicks(res, sz, xs, L) {
    var s = '', a = res.a, b = res.b, n = Math.max(2, Math.floor((sz.w - L) / 110)), step = Math.max(1, Math.round((b - a) / n));
    for (var t = a; t <= b; t += step) { var iso = E.isoDay(Math.round(res.panel.start / 864e5) + t - 1); s += '<text x="' + xs(t).toFixed(1) + '" y="' + (sz.h - 6) + '" text-anchor="middle">' + W.esc(W.MONTHS[+iso.slice(5, 7) - 1] + ' ' + iso.slice(2, 4)) + '</text>'; }
    return '<g class="ww-grid">' + s + '</g>';
  }
  function smooth7(arr, a, b) {               // centred 7-day mean, for reading the chart only
    var out = new Float64Array(arr.length).fill(NaN);
    for (var t = a; t <= b; t++) {
      var s = 0, n = 0;
      for (var u = Math.max(a, t - 3); u <= Math.min(b, t + 3); u++) { var v = arr[u - 1]; if (v === v) { s += v; n++; } }
      if (n >= 4) out[t - 1] = s / n;
    }
    return out;
  }
  function chartLines(res, sz) {
    var st = res.stat, a = res.a, b = res.b, L = 40, T = 10, B = 24;
    var zx = smooth7(z(res.x, a, b), a, b), zy0 = z(res.y, a, b), zy = new Float64Array(zy0.length).fill(NaN);
    for (var t = a; t <= b; t++) { var src = t + st.lag; if (src >= a && src <= b) zy[t - 1] = zy0[src - 1]; }
    zy = smooth7(zy, a, b);
    var lo = Infinity, hi = -Infinity;
    [zx, zy].forEach(function (s) { for (var t2 = a; t2 <= b; t2++) { var v = s[t2 - 1]; if (v === v) { lo = Math.min(lo, v); hi = Math.max(hi, v); } } });
    lo = Math.max(lo, -4); hi = Math.min(hi, 4);
    var xs = function (t) { return L + (t - a) / Math.max(1, b - a) * (sz.w - L - 8); }, f = axisFrame(sz, lo, hi, L, T, B, function (v) { return v.toFixed(1); });
    return '<svg viewBox="0 0 ' + sz.w + ' ' + sz.h + '" aria-hidden="true">' + f.svg + dateTicks(res, sz, xs, L) +
      '<path class="ww-line" d="' + linePath(zy, a, b, xs, f.ys, lo, hi) + '" style="stroke:var(--ww-compare);stroke-width:1.6"/>' +
      '<path class="ww-line" d="' + linePath(zx, a, b, xs, f.ys, lo, hi) + '" style="stroke:var(--ww-accent);stroke-width:1.8"/></svg>';
  }
  function chartLags(res, sz) {
    var st = res.stat, n = st.lags.length, L = 40, T = 10, B = 24, lim = Math.max(0.1, Math.max.apply(null, st.r.map(function (r) { return W.num(r) ? Math.abs(r) : 0; })) * 1.15);
    var f = axisFrame(sz, -lim, lim, L, T, B, function (v) { return v.toFixed(2); }), bw = (sz.w - L - 8) / n, s = '';
    st.lags.forEach(function (k, i) {
      var r = st.r[i]; if (!W.num(r)) return;
      var x = L + i * bw, y0 = f.ys(0), y1 = f.ys(r);
      s += '<rect x="' + (x + bw * 0.15).toFixed(1) + '" y="' + Math.min(y0, y1).toFixed(1) + '" width="' + (bw * 0.7).toFixed(1) + '" height="' + Math.abs(y1 - y0).toFixed(1) + '" style="fill:' + (k === st.lag ? 'var(--ww-accent)' : 'var(--ww-fill-2)') + '"/>';
      if (k % 7 === 0) s += '<text x="' + (x + bw / 2).toFixed(1) + '" y="' + (sz.h - 6) + '" text-anchor="middle">' + (k > 0 ? '+' : '') + k + '</text>';
    });
    return '<svg viewBox="0 0 ' + sz.w + ' ' + sz.h + '" aria-hidden="true">' + f.svg + s + '<g class="ww-grid"><text x="' + (sz.w - 8) + '" y="' + (sz.h - 6) + '" text-anchor="end"></text></g></svg>';
  }
  function chartTop(res, sz) {
    var st = res.stat, a = res.a, b = res.b, L = 46, T = 10, B = 24, x = res.x, lo = Infinity, hi = -Infinity;
    for (var t = a; t <= b; t++) { var v = x[t - 1]; if (v === v) { lo = Math.min(lo, v); hi = Math.max(hi, v); } }
    var pad = (hi - lo) * 0.08 || 1; lo -= pad; hi += pad;
    var xs = function (t2) { return L + (t2 - a) / Math.max(1, b - a) * (sz.w - L - 8); }, f = axisFrame(sz, lo, hi, L, T, B, fmtNum), dots = '';
    for (t = a; t <= b; t++) { v = x[t - 1]; if (v === v && v >= st.threshold) dots += '<circle cx="' + xs(t).toFixed(1) + '" cy="' + f.ys(v).toFixed(1) + '" r="2.6" style="fill:var(--ww-accent)"/>'; }
    return '<svg viewBox="0 0 ' + sz.w + ' ' + sz.h + '" aria-hidden="true">' + f.svg + dateTicks(res, sz, xs, L) +
      '<line x1="' + L + '" x2="' + (sz.w - 8) + '" y1="' + f.ys(st.threshold).toFixed(1) + '" y2="' + f.ys(st.threshold).toFixed(1) + '" style="stroke:var(--ww-accent);stroke-dasharray:4 4"/>' +
      '<path class="ww-line" d="' + linePath(x, a, b, xs, f.ys) + '" style="stroke:var(--ww-compare);stroke-width:1.4"/>' + dots + '</svg>';
  }
  function chartScatter(res, sz) {
    var st = res.stat, pts = st.points, L = 52, T = 12, B = 34, key = X.opts.metric;
    var ext = function (k) { var v = pts.map(function (p) { return p[k]; }), lo = Math.min.apply(null, v), hi = Math.max.apply(null, v), pd = (hi - lo) * 0.08 || 0.01; return [lo - pd, hi + pd]; };
    var ex = ext('x'), ey = ext('y');
    var xs = function (v) { return L + (v - ex[0]) / (ex[1] - ex[0]) * (sz.w - L - 12); }, ys = function (v) { return T + (1 - (v - ey[0]) / (ey[1] - ey[0])) * (sz.h - T - B); };
    var s = '<g class="ww-grid">';
    for (var g = 0; g <= 4; g++) {
      var vx = ex[0] + (ex[1] - ex[0]) * g / 4, vy = ey[0] + (ey[1] - ey[0]) * g / 4;
      s += '<line x1="' + xs(vx).toFixed(1) + '" x2="' + xs(vx).toFixed(1) + '" y1="' + T + '" y2="' + (sz.h - B) + '"/><text x="' + xs(vx).toFixed(1) + '" y="' + (sz.h - B + 16) + '" text-anchor="middle">' + fmtNum(vx) + '</text>';
      s += '<line x1="' + L + '" x2="' + (sz.w - 12) + '" y1="' + ys(vy).toFixed(1) + '" y2="' + ys(vy).toFixed(1) + '"/><text x="' + (L - 6) + '" y="' + (ys(vy) + 4).toFixed(1) + '" text-anchor="end">' + level(key, vy) + '</text>';
    }
    s += '<text x="' + (sz.w - 12) + '" y="' + (sz.h - 4) + '" text-anchor="end" style="font-weight:600;fill:var(--ww-text)">' + W.esc(X.opts.variable) + ' \u2192</text></g>';
    if (W.num(st.slope)) s += '<line x1="' + xs(ex[0]).toFixed(1) + '" y1="' + ys(st.intercept + st.slope * ex[0]).toFixed(1) + '" x2="' + xs(ex[1]).toFixed(1) + '" y2="' + ys(st.intercept + st.slope * ex[1]).toFixed(1) + '" style="stroke:var(--ww-accent);stroke-width:2;stroke-dasharray:6 5"/>';
    s += pts.map(function (p) {
      return '<g><title>' + W.esc(W.marketName(p.code) + ': ' + fmtNum(p.x) + ', ' + level(key, p.y)) + '</title><circle cx="' + xs(p.x).toFixed(1) + '" cy="' + ys(p.y).toFixed(1) + '" r="11" style="fill:var(--ww-accent-fill);stroke:var(--ww-card);stroke-width:1.5"/>' +
        '<text x="' + xs(p.x).toFixed(1) + '" y="' + (ys(p.y) + 3).toFixed(1) + '" text-anchor="middle" style="fill:var(--ww-on-accent);font-size:8.5px;font-weight:700">' + W.esc(p.code) + '</text></g>';
    }).join('');
    return '<svg viewBox="0 0 ' + sz.w + ' ' + sz.h + '" aria-hidden="true">' + s + '</svg>';
  }

  // the aligned data as CSV: dates, numbers and country codes only (nothing a spreadsheet could run)
  function download() {
    var res = X.result; if (!res) return;
    var safe = function (s) { return String(s).replace(/[^A-Za-z0-9_]+/g, '_').replace(/^_+|_+$/g, '') || 'value'; };
    var day0 = Math.round(res.panel.start / 864e5) - 1, lines, num = function (v) { return v === v && v !== null ? String(+v.toPrecision(10)) : ''; };
    if (res.mode === 'markets') {
      lines = ['country,' + safe(X.opts.variable) + ',chart_' + X.opts.metric].concat(res.stat.points.map(function (p) { return p.code + ',' + num(p.x) + ',' + num(p.y); }));
    } else if (res.mode === 'time') {
      lines = ['date,' + safe(X.opts.variable) + ',chart_' + X.opts.metric];
      for (var t = res.a; t <= res.b; t++) lines.push(E.isoDay(day0 + t) + ',' + num(res.pair.x[t - 1]) + ',' + num(res.pair.y[t - 1]));
    } else {
      var keys = metrics().map(function (m) { return m.key; });
      lines = ['date,' + safe(X.opts.variable) + ',top_day,' + keys.map(function (k) { return 'chart_' + k; }).join(',')];
      for (t = res.a; t <= res.b; t++) {
        var xv = res.x[t - 1];
        lines.push(E.isoDay(day0 + t) + ',' + num(xv) + ',' + (xv === xv ? (xv >= res.stat.threshold ? 1 : 0) : '') + ',' + keys.map(function (k) { return num(res.ys[k][t - 1]); }).join(','));
      }
    }
    var a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([lines.join('\n') + '\n'], { type: 'text/csv' }));
    a.download = 'worldwrapped-explore-' + res.mode + '.csv';
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(function () { URL.revokeObjectURL(a.href); }, 1000);
  }

  // ------------------------------------------------------------------ wiring
  function init(api) {
    W = api; E = window.WWEda;
    if (!E || !W.App.data.eda || !W.App.data.events) return;
    var root = W.App.root, drop = $('[data-ex-drop]'), file = $('[data-ex-file]');
    if (!drop) return;
    var readFile = function (f) {
      if (!f) return;
      var rd = new FileReader();
      rd.onload = function () { accept(new Uint8Array(rd.result), f.name); };
      rd.readAsArrayBuffer(f.slice(0, maxBytes(f.name) + 1));   // never read more than the limit (+1 to notice)
    };
    file.addEventListener('change', function () { readFile(file.files[0]); file.value = ''; });
    ['dragenter', 'dragover'].forEach(function (t) { drop.addEventListener(t, function (e) { e.preventDefault(); drop.classList.add('is-over'); }); });
    ['dragleave', 'drop'].forEach(function (t) { drop.addEventListener(t, function (e) { e.preventDefault(); drop.classList.remove('is-over'); }); });
    drop.addEventListener('drop', function (e) { if (e.dataTransfer && e.dataTransfer.files[0]) readFile(e.dataTransfer.files[0]); });
    W.App.actions['ex-paste'] = function () {
      var t = $('[data-ex-text]').value;
      if (!t.trim()) { W.toast('Paste some data first'); return; }
      accept(new TextEncoder().encode(t), /^\s*[\[{]/.test(t) ? 'pasted.json' : 'pasted.csv');
    };
    W.App.actions['ex-example'] = function (el) {
      var kind = el.getAttribute('data-example');
      var txt = kind === 'news' ? exampleNews() : kind === 'spotify' ? exampleSpotify() : exampleDaylight();
      if (!txt) { W.toast('This build has no news data'); return; }
      if (kind === 'news' || kind === 'spotify') { X.opts.mode = 'time'; X.opts.metric = 'valence'; }
      accept(new TextEncoder().encode(txt), kind === 'news' ? 'guardian-coverage.csv' : kind === 'spotify' ? 'Streaming_History_Audio_example.json' : 'daylight.csv');
    };
    W.App.actions['ex-download'] = download;
    var soon = function () { clearTimeout(runSoon); runSoon = setTimeout(run, 60); };
    var setOpt = function (k, v) { X.opts[k] = v; if (k === 'mode') modeRows(); soon(); };
    W.App.segHandlers.exmode = function (v) { setOpt('mode', v); };
    W.App.segHandlers.exagg = function (v) { setOpt('agg', v); };
    W.App.segHandlers.extransform = function (v) { setOpt('transform', v); };
    W.App.segHandlers.exsmooth = function (v) { W.setSeg('exsmooth2', v); setOpt('smooth', +v); };
    W.App.segHandlers.exsmooth2 = function (v) { W.setSeg('exsmooth', v); setOpt('smooth', +v); };
    W.App.segHandlers.exlag = function (v) { setOpt('lag', +v); };
    W.App.segHandlers.exq = function (v) { setOpt('q', +v); };
    W.App.segHandlers.exdayfirst = function (v) { X.dayfirst = v; };
    root.addEventListener('change', function (e) {
      var el = e.target.closest && e.target.closest('[data-ex-opt]');
      if (!el) return;
      var k = el.getAttribute('data-ex-opt'), v = el.value;
      if ((k === 'from' || k === 'to') && !/^\d{4}-\d\d-\d\d$/.test(v)) return;
      setOpt(k, v);
    });
    window.WWExplore = { state: X, accept: accept, run: run };
  }

  window.WWModules = (window.WWModules || []).concat([{ name: 'explore', init: init }]);
})();
