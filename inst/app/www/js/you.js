/* WorldWrapped "You" (plugs into worldwrapped.js through window.WWModules).
 * Read your Spotify history (JSON files or the zip Spotify sends) in the browser, check every file with
 * the Explore chapter's JSON reader, and draw your listening against the charts: your numbers, top songs
 * and artists (with previews), habits, hours, countries, your sound against your country's and the
 * world's charts, taste twins, early finds, your mood over time (day by day inside the charts' period;
 * the charts' average for the same month outside it) and the news of your years. Files never leave the
 * browser: in Shiny the server only sends the song catalogue and, on request, the news of a date range.
 * Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to re-parse. */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var W, YE, EDA, Y = { files: [], rows: null, res: null, cat: null, catP: null, year: 'all', busy: false, seq: 0 };
  var ZIP_TOTAL = 600e6, ZIP_ENTRIES = 400;

  function $(s) { return W.$(s, W.App.root); }
  function rules() { return W.App.data.you; }
  function fold() { if (!Y.fold) Y.fold = YE.makeFold(rules().fold_from, rules().fold_to); return Y.fold; }
  function flagOf(cc) { cc = String(cc || '').toUpperCase(); return /^[A-Z]{2}$/.test(cc) ? String.fromCodePoint(0x1F1E6 + cc.charCodeAt(0) - 65, 0x1F1E6 + cc.charCodeAt(1) - 65) : ''; }
  var REGION = null;
  try { REGION = new Intl.DisplayNames(['en'], { type: 'region' }); } catch (e) { REGION = null; }
  function cname(cc) { var m = W.App.meta.marketBy[cc]; if (m) return m.name; try { return REGION ? REGION.of(cc) : cc; } catch (e) { return cc; } }
  function fmtH(h) { return h >= 100 ? W.fmtInt(h) : h >= 10 ? h.toFixed(0) : h.toFixed(1); }
  function pct(x) { return W.num(x) ? Math.round(100 * x) + '%' : '\u2013'; }
  function sidOf(uri) { var m = /^spotify:track:([0-9A-Za-z]{22})$/.exec(String(uri || '')); return m ? m[1] : null; }
  function dayNum(iso) { return Math.round(Date.parse(iso + 'T00:00:00Z') / 864e5); }

  // ------------------------------------------------------------------ the catalogue (embedded, or from the server)
  function catalogue() {
    if (Y.catP) return Y.catP;
    Y.catP = new Promise(function (resolve, reject) {
      var node = document.getElementById('ww-catalogue');
      if (node) setTimeout(function () { try { resolve(YE.decodeCatalogue(JSON.parse(node.textContent))); } catch (e) { reject(e); } }, 0);
      else W.request('catalogue', {}).then(function (c) { resolve(YE.decodeCatalogue(c)); }, reject);
    }).then(function (c) { Y.cat = c; return c; });
    Y.catP.catch(function () { Y.catP = null; });
    return Y.catP;
  }

  // ------------------------------------------------------------------ zip files (Spotify's my_spotify_data.zip)
  function u16(b, o) { return b[o] | (b[o + 1] << 8); }
  function u32(b, o) { return (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16)) + b[o + 3] * 16777216; }
  function inflate(bytes, expect) {
    if (typeof DecompressionStream === 'undefined') return Promise.reject(new Error('this browser cannot open zip files: unzip it and drop the JSON files'));
    var ds = new DecompressionStream('deflate-raw'), w = ds.writable.getWriter();
    w.write(bytes); w.close();
    var reader = ds.readable.getReader(), parts = [], total = 0;
    return (function pump() {
      return reader.read().then(function (r) {
        if (r.done) {
          var out = new Uint8Array(total), o = 0;
          parts.forEach(function (p) { out.set(p, o); o += p.length; });
          return out;
        }
        total += r.value.length;
        if (total > expect || total > rules().json_bytes_max) { reader.cancel(); throw new Error('a file inside the zip is larger than it says'); }
        parts.push(r.value);
        return pump();
      });
    })();
  }
  function readZip(bytes) {
    var b = bytes, eocd = -1;
    for (var i = b.length - 22; i >= Math.max(0, b.length - 65557); i--) { if (u32(b, i) === 0x06054b50) { eocd = i; break; } }
    if (eocd < 0) return Promise.reject(new Error('not a zip file'));
    var count = u16(b, eocd + 10), off = u32(b, eocd + 16);
    if (count === 0xffff || off === 0xffffffff) return Promise.reject(new Error('this zip is too large to open here: unzip it and drop the JSON files'));
    var want = [], total = 0, re = new RegExp(rules().files, 'i');
    for (var k = 0, p = off; k < count && k < ZIP_ENTRIES; k++) {
      if (u32(b, p) !== 0x02014b50) return Promise.reject(new Error('the zip file is damaged'));
      var method = u16(b, p + 10), csize = u32(b, p + 20), usize = u32(b, p + 24), nlen = u16(b, p + 28), xlen = u16(b, p + 30), clen = u16(b, p + 32), loc = u32(b, p + 42);
      var name = new TextDecoder('utf-8').decode(b.subarray(p + 46, p + 46 + nlen)), base = name.split('/').pop();
      if (re.test(base) && (method === 0 || method === 8)) {
        if (usize > rules().json_bytes_max) return Promise.reject(new Error(base + ' is larger than ' + Math.round(rules().json_bytes_max / 1e6) + ' MB'));
        total += usize;
        if (total > ZIP_TOTAL) return Promise.reject(new Error('the listening files in this zip add up to more than ' + Math.round(ZIP_TOTAL / 1e6) + ' MB'));
        want.push({ name: base, method: method, csize: csize, usize: usize, loc: loc });
      }
      p += 46 + nlen + xlen + clen;
    }
    if (!want.length) return Promise.reject(new Error('no Spotify listening files in this zip (Streaming_History_*.json or StreamingHistory_*.json)'));
    return want.reduce(function (pr, e) {
      return pr.then(function (acc) {
        if (u32(b, e.loc) !== 0x04034b50) throw new Error('the zip file is damaged');
        var start = e.loc + 30 + u16(b, e.loc + 26) + u16(b, e.loc + 28), data = b.subarray(start, start + e.csize);
        var got = e.method === 0 ? Promise.resolve(data) : inflate(data, e.usize);
        return got.then(function (u) {
          if (u.length !== e.usize) throw new Error(e.name + ' did not unpack to its stated size');
          acc.push({ name: e.name, bytes: u }); return acc;
        });
      });
    }, Promise.resolve([]));
  }

  // ------------------------------------------------------------------ reading and checking files
  function checkFile(f) {
    var ed = W.App.data.eda, L = ed.rules.limits, J = ed.rules.json;
    if (!/\.json$/i.test(f.name)) return { name: f.name, ok: false, error: 'not a JSON file' };
    if (f.bytes.length > L.json_bytes) return { name: f.name, ok: false, error: 'larger than ' + Math.round(L.json_bytes / 1e6) + ' MB' };
    var text;
    try { text = new TextDecoder('utf-8', { fatal: true }).decode(f.bytes); } catch (e) { return { name: f.name, ok: false, error: 'not UTF-8 text' }; }
    text = text.replace(/^\ufeff/, '');
    var t = EDA.jsonTable(text, 'json', L, J);
    if (!t.ok) return { name: f.name, ok: false, error: t.error };
    var r = YE.fromTable(t);
    if (!r.kind) return { name: f.name, ok: false, error: 'not a Spotify listening history (no ts and ms_played, or endTime and msPlayed)' };
    var days = r.rows.map(function (x) { return Math.floor(x.t / 86400); });
    var dmin = Infinity, dmax = -Infinity; days.forEach(function (d) { if (d < dmin) dmin = d; if (d > dmax) dmax = d; });
    return { name: f.name, ok: true, kind: r.kind, rows: r.rows, n: r.rows.length, first: r.rows.length ? YE.isoDay(dmin) : null, last: r.rows.length ? YE.isoDay(dmax) : null,
             personal: t.header.filter(function (h) { return /^(ip_addr|username|user_agent)/i.test(h); }) };
  }
  var KIND = { extended: 'extended history', account: 'account data', 'account-podcast': 'account data (podcasts)' };
  function accept(files) {
    var ticket = ++Y.seq, report = $('[data-you-report]');
    $('[data-you-report-title]').textContent = 'Reading';
    report.innerHTML = '<p class="ww-empty ww-ex-busy"><i></i>Reading ' + W.plural(files.length, 'file') + '\u2026</p>';
    var expand = files.map(function (f) {
      if (/\.zip$/i.test(f.name)) return readZip(f.bytes).then(function (inner) { return inner.map(function (x) { x.from = f.name; return x; }); }, function (e) { return [{ name: f.name, error: e.message }]; });
      return Promise.resolve([f]);
    });
    Promise.all(expand).then(function (lists) {
      if (ticket !== Y.seq) return;
      var all = [].concat.apply([], lists);
      setTimeout(function () {
        var checked = all.map(function (f) { return f.error ? { name: f.name, ok: false, error: f.error } : checkFile(f); });
        var good = checked.filter(function (c) { return c.ok && c.n; });
        Y.files = checked;
        Y.rows = good.length ? YE.combine(good.map(function (c) { return c.rows; })) : null;
        good.forEach(function (c) { c.rows = null; });
        renderReport();
        if (!Y.rows || !Y.rows.length) { $('[data-you-out]').hidden = true; return; }
        $('[data-you-report-title]').textContent = 'Matching your songs';
        catalogue().then(function () { if (ticket === Y.seq) analyse(); }, function (e) {
          renderReport('The song catalogue could not be loaded (' + e.message + '): your numbers are shown without the charts.');
          analyse();
        });
      }, 20);
    });
  }
  function renderReport(extra) {
    var files = Y.files, ok = files.filter(function (f) { return f.ok; }), bad = files.filter(function (f) { return !f.ok; });
    var n = Y.rows ? Y.rows.length : 0;
    $('[data-you-report-title]').textContent = n ? W.fmtInt(n) + ' streams read' : 'Nothing to read yet';
    var personal = [].concat.apply([], ok.map(function (f) { return f.personal || []; })).filter(function (v, i, a) { return a.indexOf(v) === i; });
    $('[data-you-report]').innerHTML = '<ul class="ww-ex-checks">' + files.map(function (f) {
      return '<li class="is-' + (f.ok ? 'pass' : 'fail') + '"><i aria-hidden="true">' + (f.ok ? '\u2713' : '\u2715') + '</i><span><b>' + W.esc(f.name) + '</b> <span>' +
        (f.ok ? W.esc(KIND[f.kind] || f.kind) + ': ' + W.fmtInt(f.n) + ' streams' + (f.first ? ', ' + W.esc(f.first) + ' to ' + W.esc(f.last) : '') : 'skipped: ' + W.esc(f.error)) + '</span></span></li>';
    }).join('') + '</ul>' +
      (personal.length ? '<p class="ww-note">Left unread: ' + W.esc(personal.join(', ')) + '.</p>' : '') +
      (n && ok.length > 1 ? '<p class="ww-note">Streams that appear in two files are counted once.</p>' : '') +
      (extra ? '<p class="ww-form-error">' + W.esc(extra) + '</p>' : '') + (bad.length && !n ? '<p class="ww-note">Nothing readable: check that these are the files from Spotify\u2019s data download.</p>' : '');
  }

  // ------------------------------------------------------------------ the analysis
  function homeOf(sum) {
    var pick = $('[data-you-home]').value;
    if (pick) return pick;
    var c = sum.countries[0];
    return c ? c.code : null;
  }
  function analyse() {
    var rows = Y.rows, pick = $('[data-you-home]').value;
    var sum = YE.summary(rows, rules().offsets);
    if (pick && !sum.has_country) {                      // account data: read its hours in the home country's time
      var off = rules().offsets[pick] || 0;
      var heat = []; for (var w = 0; w < 7; w++) heat.push(new Array(24).fill(0));
      rows.forEach(function (r) { if (r.kind !== 'music') return; var lt = r.t + off * 3600, d = Math.floor(lt / 86400); heat[(d + 4) % 7][Math.floor((lt - d * 86400) / 3600)] += r.ms; });
      sum.heat = heat;
    }
    var home = homeOf(sum), res = { sum: sum, home: home };
    if (Y.cat) {
      var idx = YE.match(rows, Y.cat, fold());
      res.idx = idx;
      res.charts = YE.charts(rows, idx, Y.cat, home);
      var f = dayNum(sum.totals.first), l = dayNum(sum.totals.last);
      res.daily = YE.daily(rows, idx, Y.cat, f, l);
    }
    Y.res = res;
    $('[data-you-report-title]').textContent = W.fmtInt(rows.length) + ' streams read';
    $('[data-you-out]').hidden = false;
    render();
  }

  // ------------------------------------------------------------------ drawing
  function card(kicker, title, body, cls) {
    return '<article class="ww-card' + (cls ? ' ' + cls : '') + '"><div class="ww-card-head"><div><p class="ww-label">' + kicker + '</p><h3 class="ww-card-title">' + title + '</h3></div></div>' + body + '</article>';
  }
  function meter(label, v, note) {
    return '<div class="ww-you-meter"><span>' + W.esc(label) + '</span><b>' + pct(v) + '</b><i><em style="width:' + (W.num(v) ? (100 * v).toFixed(1) : 0) + '%"></em></i>' + (note ? '<small>' + W.esc(note) + '</small>' : '') + '</div>';
  }
  function songRow(e, i, valHtml) {
    var parts = String(e.label).split(' \u2014 '), sid = sidOf(e.uri);
    var t = { name: parts[0], artists: parts.slice(1).join(' \u2014 '), cover: (parts[0].length + (parts[1] || '').length) % 8, sid: sid };
    return '<div class="ww-row is-static"><span class="ww-row-rank">' + (i + 1) + '</span>' + W.coverHtml(t, 'sm') +
      '<span class="ww-row-main"><b>' + W.esc(t.name) + '</b><span>' + W.esc(t.artists) + '</span></span>' +
      (sid ? W.playBtn(t, 'sm', false) : '<span></span>') + '<span class="ww-row-val">' + valHtml + '</span></div>';
  }
  function yearFilter(rows) {
    if (Y.year === 'all') return rows;
    return rows.filter(function (r) { return YE.isoDay(r.day).slice(0, 4) === Y.year; });
  }
  function render() {
    var res = Y.res, s = res.sum, t = s.totals, box = $('[data-you-out]');
    var years = Object.keys(s.years).sort();
    var stat = function (v, l) { return '<div class="ww-nd-stat"><b>' + v + '</b><span>' + l + '</span></div>'; };
    var html = '<div class="ww-you-hero"><p class="ww-kicker">Your listening \u00b7 ' + W.esc(W.fmtDate(t.first)) + ' to ' + W.esc(W.fmtDate(t.last)) + '</p>' +
      '<div class="ww-nd-stats">' + stat(fmtH(t.music_hours), 'hours of music') + stat(W.fmtInt(t.plays), 'plays (30 s or more)') + stat(W.fmtInt(t.tracks), 'songs') +
      stat(W.fmtInt(t.artists), 'artists') + stat(W.fmtInt(t.days), 'days with music') + stat(W.fmtInt(s.streak), 'days in a row, at most') +
      (s.countries.length ? stat(s.countries.length, s.countries.length === 1 ? 'country' : 'countries') : '') +
      (t.podcast_hours >= 0.5 ? stat(fmtH(t.podcast_hours), 'hours of podcasts') : '') + '</div></div>';
    // tops, by year
    html += '<div class="ww-you-years">' + '<div class="ww-seg is-sm" role="radiogroup" aria-label="Year" data-seg="youyear">' + ['all'].concat(years).map(function (y) {
      return '<button type="button" role="radio" aria-checked="' + (Y.year === y) + '" tabindex="' + (Y.year === y ? 0 : -1) + '" data-value="' + y + '">' + (y === 'all' ? 'All years' : y) + '</button>';
    }).join('') + '</div></div><div class="ww-you-tops" data-you-tops></div>';
    html += '<div class="ww-grid-2 ww-you-grid2">' + habitsCard(s) + whenCard(s) + '</div>';
    html += '<div class="ww-grid-2 ww-you-grid2">' + whereCard(s) + monthsCard(s) + '</div>';
    html += chartsSection(res);
    html += '<div data-you-mood></div><div data-you-news></div>';
    box.innerHTML = html;
    renderTops();
    renderMood();
    renderNews();
    fetchMedia();
  }
  // Shiny: covers and previews for your top songs (their ids, titles and artists only), a few at a time
  function fetchMedia() {
    var opt = $('[data-you-media]');
    if (W.App.mode !== 'shiny' || !opt || !opt.checked || !Y.res) return;
    var s = Y.res.sum, c = Y.res.charts, seen = {}, ids = [], names = [], artists = [];
    var add = function (e) {
      var sid = sidOf(e.uri); if (!sid || seen[sid]) return; seen[sid] = 1;
      var parts = String(e.label).split(' \u2014 ');
      ids.push(sid); names.push(parts[0]); artists.push(parts.slice(1).join(' \u2014 '));
    };
    s.top_tracks.slice(0, 40).forEach(add);
    if (c) { c.hits.forEach(add); c.early.forEach(add); }
    ids = ids.slice(0, 60);
    if (!ids.length) return;
    var ticket = Y.seq, round = 0;
    var ask = function () {
      W.App.transport.request('media', { ids: ids, names: names.slice(0, 60), artists: artists.slice(0, 60), fetch: true }).then(function (r) {
        if (ticket !== Y.seq) return;
        var m = W.App.media = W.App.media || { covers: {}, previews: {} };
        Object.keys(r.covers || {}).forEach(function (k) { if (r.covers[k]) m.covers[k] = r.covers[k]; });
        Object.keys(r.previews || {}).forEach(function (k) { if (r.previews[k]) m.previews[k] = r.previews[k]; });
        renderTops();
        if (r.missing > 0 && ++round < 6) ask();
      }, function () { /* no covers: the generated ones stay */ });
    };
    ask();
  }
  function renderTops() {
    var box = $('[data-you-tops]'); if (!box) return;
    var rows = yearFilter(Y.rows);
    var s = YE.summary(rows, rules().offsets);
    var songs = s.top_tracks.slice(0, 10), arts = s.top_artists.slice(0, 10), maxA = arts.length ? arts[0].ms : 1;
    box.innerHTML = '<div class="ww-grid-2">' +
      card('Your top songs' + (Y.year === 'all' ? '' : ' \u00b7 ' + Y.year), 'On repeat', '<div class="ww-rows is-compact" data-you-songs>' + songs.map(function (e, i) {
        return songRow(e, i, W.fmtInt(e.ms / 60000) + '<small>min \u00b7 ' + W.fmtInt(e.plays) + ' plays</small>');
      }).join('') + '</div>' + (songs.some(function (e) { return sidOf(e.uri); }) ? '<p class="ww-note">Press play for a 30-second preview, through Spotify\u2019s player.</p>' : '')) +
      card('Your top artists' + (Y.year === 'all' ? '' : ' \u00b7 ' + Y.year), 'The names you came back to', '<div class="ww-you-bars">' + arts.map(function (a, i) {
        return '<div class="ww-hbar"><span>' + (i + 1) + '. ' + W.esc(a.label) + '<small>' + Math.round(a.ms / 3.6e6 * 10) / 10 + ' h \u00b7 ' + W.fmtInt(a.plays) + ' plays</small></span><i style="--w:' + (100 * a.ms / maxA).toFixed(1) + '%"></i></div>';
      }).join('') + '</div>') + '</div>';
    // your top song plays when you reach the list (when its preview is known)
    var list = W.$('[data-you-songs]', box), lead = songs.filter(function (e) { return sidOf(e.uri); })[0];
    if (list && lead) {
      var parts = String(lead.label).split(' \u2014 ');
      list.setAttribute('data-autoplay-sid', sidOf(lead.uri)); list.setAttribute('data-name', parts[0]); list.setAttribute('data-artists', parts.slice(1).join(' \u2014 '));
      W.Player.watch(list);
    }
  }
  var STARTS = { clickrow: 'You picked it', trackdone: 'It followed the last song', fwdbtn: 'Skipped forward to it', backbtn: 'Went back to it',
                 playbtn: 'Pressed play', remote: 'From another device', appload: 'The app opened on it', trackerror: 'After an error', unknown: 'Unknown' };
  function habitsCard(s) {
    var h = s.habits, starts = s.starts, tot = starts.reduce(function (a, x) { return a + x.plays + 0; }, 0) || 1;
    var stTot = starts.reduce(function (a, x) { return a + x.ms; }, 0) || 1, plat = s.platforms, plTot = plat.reduce(function (a, x) { return a + x.ms; }, 0) || 1;
    var body = (s.has_flags ? meter('Skipped', h.skipped, 'of your music streams') + meter('On shuffle', h.shuffle) + meter('Offline', h.offline) + meter('Private session', h.incognito) :
      '<p class="ww-note">The account data has no skips, shuffle or devices: the extended history does.</p>') +
      (starts.length ? '<p class="ww-label">How songs started</p>' + starts.slice(0, 4).map(function (x) { return meter(STARTS[x.key] || x.key, x.ms / stTot); }).join('') : '') +
      (plat.length ? '<p class="ww-label">Where you pressed play</p>' + plat.slice(0, 4).map(function (x) { return meter(x.label, x.ms / plTot); }).join('') : '');
    return card('How you listen', 'Your habits', body);
  }
  function whenCard(s) {
    var days = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], max = 0;
    s.heat.forEach(function (r) { r.forEach(function (v) { if (v > max) max = v; }); });
    var cw = 15, ch = 16, svg = '<svg class="ww-you-heat" viewBox="0 0 ' + (40 + 24 * cw) + ' ' + (7 * ch + 20) + '" role="img" aria-label="Listening by weekday and hour">';
    s.heat.forEach(function (r, d) {
      svg += '<text x="0" y="' + (d * ch + 12) + '" class="ww-axis">' + days[d] + '</text>';
      r.forEach(function (v, hr) {
        var a = max ? v / max : 0;
        svg += '<rect x="' + (40 + hr * cw) + '" y="' + (d * ch) + '" width="' + (cw - 2) + '" height="' + (ch - 2) + '" rx="3" style="fill:var(--ww-accent);fill-opacity:' + (0.06 + 0.94 * a).toFixed(3) + '"><title>' + days[d] + ' ' + hr + ':00, ' + Math.round(v / 60000) + ' min</title></rect>';
      });
    });
    [0, 6, 12, 18].forEach(function (hr) { svg += '<text x="' + (40 + hr * cw) + '" y="' + (7 * ch + 14) + '" class="ww-axis">' + hr + ':00</text>'; });
    svg += '</svg>';
    var peak = { v: -1 }; s.heat.forEach(function (r, d) { r.forEach(function (v, hr) { if (v > peak.v) peak = { v: v, d: d, h: hr }; }); });
    var night = 0, all = 0; s.heat.forEach(function (r) { r.forEach(function (v, hr) { all += v; if (hr < 5) night += v; }); });
    var long = ['Sundays', 'Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays'];
    return card('When you listen', peak.v > 0 ? long[peak.d] + ' around ' + peak.h + ':00' : 'When you listen', svg +
      '<p class="ww-note">' + pct(all ? night / all : NaN) + ' of your music between midnight and 5 am. ' + (s.has_country ? 'Local time of the country you listened from (usual offset, no summer time).' : 'UTC: pick your home country to read your own hours.') + '</p>');
  }
  function whereCard(s) {
    if (!s.countries.length) return card('Where you listen', 'No countries in these files', '<p class="ww-note">The account data does not say where you listened; the extended history does (conn_country).</p>');
    var max = s.countries[0].hours || 1;
    return card('Where you listen', s.countries.length === 1 ? 'All in ' + W.esc(cname(s.countries[0].code)) : W.esc(cname(s.countries[0].code)) + ' and ' + (s.countries.length - 1) + ' more',
      '<div class="ww-you-bars">' + s.countries.slice(0, 8).map(function (c) {
        return '<div class="ww-hbar"><span>' + flagOf(c.code) + ' ' + W.esc(cname(c.code)) + '<small>' + W.plural(c.days, 'day') + ' \u00b7 ' + fmtH(c.hours) + ' h</small></span><i style="--w:' + (100 * c.hours / max).toFixed(1) + '%"></i></div>';
      }).join('') + '</div>');
  }
  function monthsCard(s) {
    var keys = Object.keys(s.months).sort();
    if (!keys.length) return '';
    var max = Math.max.apply(null, keys.map(function (k) { return s.months[k]; })), n = keys.length, w = 600, h = 130, bw = w / n;
    var svg = '<svg class="ww-you-months" viewBox="0 0 ' + w + ' ' + (h + 16) + '" preserveAspectRatio="none" role="img" aria-label="Music hours per month">';
    keys.forEach(function (k, i) {
      var hh = s.months[k] / max * (h - 4);
      svg += '<rect x="' + (i * bw + 0.5).toFixed(1) + '" y="' + (h - hh).toFixed(1) + '" width="' + Math.max(bw - 1, 1).toFixed(1) + '" height="' + hh.toFixed(1) + '" rx="1.5"><title>' + k + ': ' + fmtH(s.months[k] / 3.6e6) + ' h</title></rect>';
    });
    svg += '</svg>';
    var best = keys.reduce(function (a, k) { return s.months[k] > s.months[a] ? k : a; }, keys[0]);
    var mn = W.MONTHS ? W.MONTHS[+best.slice(5) - 1] + ' ' + best.slice(0, 4) : best;
    return card('Month by month', 'Your biggest month: ' + W.esc(mn), svg + '<p class="ww-nd-tl-axis"><span>' + W.esc(keys[0]) + '</span><span>' + W.esc(keys[n - 1]) + '</span></p>');
  }

  // ------------------------------------------------------------------ you and the charts
  var FEAT_LABEL = { valence: 'Happiness', energy: 'Energy', danceability: 'Danceability', acousticness: 'Acousticness', speechiness: 'Speechiness', tempo: 'Tempo' };
  function profiles() { var p = W.App.data.periods.all || W.App.data.periods[W.App.meta.default_period]; return { by: p.profileBy, dna: p.dna }; }
  function chartsSection(res) {
    if (!res.charts) return '';
    var c = res.charts, pr = profiles(), home = res.home && pr.by[res.home] ? pr.by[res.home] : null;
    var rowsH = YE.FEATS.map(function (f) {
      var you = c.profile[f], hv = home ? home[f] : NaN, wv = pr.dna[f];
      var scale = f === 'tempo' ? function (v) { return (v - 60) / 120; } : function (v) { return v; };
      var fmt = f === 'tempo' ? function (v) { return W.num(v) ? Math.round(v) + ' BPM' : '\u2013'; } : function (v) { return W.num(v) ? Math.round(100 * v) + '%' : '\u2013'; };
      var bar = function (v, cls) { return '<i class="' + cls + '" style="width:' + (W.num(v) ? Math.max(2, Math.min(100, 100 * scale(v))).toFixed(1) : 0) + '%"></i>'; };
      return '<div class="ww-you-prof"><span>' + FEAT_LABEL[f] + '</span><div>' + bar(you, 'is-you') + bar(hv, 'is-home') + bar(wv, 'is-world') + '</div><b>' + fmt(you) + '</b><small>' + (home ? fmt(hv) + ' \u00b7 ' : '') + fmt(wv) + '</small></div>';
    }).join('');
    var legend = '<div class="ww-legend is-inline"><span><i style="--c:var(--ww-accent)"></i>You</span>' + (home ? '<span><i style="--c:var(--ww-good)"></i>' + W.esc(cname(res.home)) + '\u2019s charts</span>' : '') + '<span><i style="--c:var(--ww-compare)"></i>The world\u2019s charts</span></div>';
    var twins = c.twins.slice(0, 5).map(function (x) {
      return '<div class="ww-hbar"><span>' + flagOf(x.code) + ' ' + W.esc(cname(x.code)) + '<small>\u00d7' + x.lift.toFixed(1) + ' a typical chart song \u00b7 ' + (100 * x.share).toFixed(1) + '% of your taste</small></span><i style="--w:' + (100 * x.lift / (c.twins[0].lift || 1)).toFixed(1) + '%"></i></div>';
    }).join('');
    var early = c.early.length ? '<div class="ww-rows is-compact">' + c.early.slice(0, 5).map(function (e, i) {
      return songRow(e, i, e.ahead + '<small>days early</small>');
    }).join('') + '</div><p class="ww-note">You played ' + W.plural(c.n_early, 'song') + ' at least twice before it first reached any country\u2019s Top 50 (songs that entered the charts after ' + W.esc(W.fmtDate(Y.cat.start)) + ').</p>' :
      '<p class="ww-note">None of your songs was on your playlist before it first charted: no early finds this time (or your history starts after they charted).</p>';
    var hits = c.hits.length ? '<div class="ww-rows is-compact">' + c.hits.slice(0, 6).map(function (e, i) {
      return songRow(e, i, '#' + e.best + '<small>best \u00b7 ' + e.reach + ' countries</small>');
    }).join('') + '</div>' : '<p class="ww-empty">No chart songs in your history.</p>';
    return '<div class="ww-you-charts"><p class="ww-kicker ww-you-kicker">You and the charts</p>' +
      '<h3 class="ww-you-h">' + pct(c.matched) + ' of your music was songs that charted' + (res.home && W.num(c.home_share) ? ', ' + pct(c.home_share) + ' songs that charted in ' + W.esc(cname(res.home)) : '') + '.</h3>' +
      '<div class="ww-grid-2 ww-you-grid2">' + card('Your sound', 'You against the charts', rowsH + legend + '<p class="ww-note">The sound of the ' + W.fmtInt(c.matched_songs) + ' chart songs you played, weighted by your minutes' + (home ? '' : '. Pick a home country to compare with its charts') + '.</p>') +
      card('Taste twins', c.twins.length ? 'Your charts would look like ' + W.esc(cname(c.twins[0].code)) + '\u2019s' : 'Taste twins', '<div class="ww-you-bars">' + twins + '</div><p class="ww-note">Each chart song you played shares your minutes among the countries where it charted (a local hit counts for its country, a worldwide hit a little for each), compared with what a typical chart song gives each country: \u00d72 means your songs point at that country twice as much.</p>') + '</div>' +
      '<div class="ww-grid-2 ww-you-grid2">' + card('Early finds', 'Before the world caught on', early) + card('Your chart hits', 'The hits you played most', hits) + '</div></div>';
  }

  // your mood against the charts: day by day inside the charts' period, the month's average outside it
  function renderMood() {
    var box = $('[data-you-mood]'), res = Y.res;
    if (!box || !res.daily || !res.home) { if (box) box.innerHTML = ''; return; }
    W.panel().then(function (panel) {
      var ci = panel.codes.indexOf(res.home), nd = panel.days;
      if (ci < 0) { box.innerHTML = ''; return; }
      var pv = panel.values.valence, p0 = Math.round(panel.start / 864e5);
      // the charts' average for each month of the year (the reference outside the charts' dates)
      var msum = new Array(12).fill(0), mn = new Array(12).fill(0);
      for (var d = 0; d < nd; d++) { var v = pv[ci * nd + d]; if (v === v) { var m = new Date((p0 + d) * 864e5).getUTCMonth(); msum[m] += v; mn[m]++; } }
      var ref = msum.map(function (s, m) { return mn[m] ? s / mn[m] : NaN; });
      // months of your listening
      var dl = res.daily, months = {}, order = [];
      dl.valence.forEach(function (v, i) {
        var day = dl.first + i, k = YE.isoDay(day).slice(0, 7);
        if (!months[k]) { months[k] = { you: 0, w: 0, ch: 0, chn: 0, inside: false }; order.push(k); }
        var mm = months[k], mins = dl.minutes[i];
        if (v === v && mins > 0) { mm.you += v * mins; mm.w += mins; }
        var pi = day - p0;
        if (pi >= 0 && pi < nd) { var cv = pv[ci * nd + pi]; if (cv === cv) { mm.ch += cv; mm.chn++; mm.inside = true; } }
      });
      var pts = order.map(function (k) {
        var mm = months[k], m = +k.slice(5) - 1;
        return { k: k, you: mm.w ? mm.you / mm.w : NaN, ref: mm.inside && mm.chn ? mm.ch / mm.chn : ref[m], inside: mm.inside };
      });
      var inside = pts.filter(function (p) { return p.inside; }).length, outside = pts.length - inside;
      // day by day, inside the charts' dates: your daily happiness against the charts', on day-to-day changes
      var stat = '';
      var a = Math.max(dl.first, p0), b = Math.min(dl.first + dl.valence.length - 1, p0 + nd - 1);
      if (b - a >= 60) {
        var len = b - a + 1, x = new Float64Array(len), y = new Float64Array(len);
        for (var t = 0; t < len; t++) { x[t] = dl.valence[a - dl.first + t]; y[t] = pv[ci * nd + (a - p0 + t)]; }
        try {
          var xs = EDA.prep(x, 1, len, 7, 'change'), ys = EDA.prep(y, 1, len, 7, 'change');
          var lc = EDA.lagcor(xs, ys, 1, len, 0, 7);
          stat = '<p class="ww-you-stat"><b>Day by day (' + W.plural(lc.n, 'day') + ' inside the charts\u2019 dates):</b> r = ' + lc.r_best.toFixed(2) + ', p = ' + lc.p.toFixed(3) +
            (lc.p <= 0.05 ? '. Your happiness moved with ' + W.esc(cname(res.home)) + '\u2019s charts.' : '. No clear link between your days and the charts\u2019 days.') + ' (7-day means, day-to-day changes; tested on copies of your series shifted by whole weeks.)</p>';
        } catch (e) { stat = ''; }
      }
      var W0 = 640, H = 190, n = pts.length, vals = [];
      pts.forEach(function (p) { if (W.num(p.you)) vals.push(p.you); if (W.num(p.ref)) vals.push(p.ref); });
      if (!vals.length) { box.innerHTML = ''; return; }
      var lo = Math.min.apply(null, vals) - 0.02, hi = Math.max.apply(null, vals) + 0.02;
      var X = function (i) { return 30 + i * (W0 - 40) / Math.max(1, n - 1); }, Yf = function (v) { return 10 + (hi - v) / (hi - lo) * (H - 30); };
      var path = function (key, onlyInside) {
        var dstr = '', on = false;
        pts.forEach(function (p, i) {
          var v = p[key], ok = W.num(v) && (onlyInside == null || p.inside === onlyInside);
          if (ok) { dstr += (on ? 'L' : 'M') + X(i).toFixed(1) + ',' + Yf(v).toFixed(1); on = true; } else on = false;
        });
        return dstr;
      };
      var band = '', i0 = -1, i1 = -1;
      pts.forEach(function (p, i) { if (p.inside) { if (i0 < 0) i0 = i; i1 = i; } });
      if (i0 >= 0) band = '<rect class="ww-nd-river-span" x="' + (X(i0) - 4).toFixed(1) + '" y="6" width="' + (X(i1) - X(i0) + 8).toFixed(1) + '" height="' + (H - 22) + '" rx="6"/><text class="ww-axis is-span" x="' + (X(i0) + 2).toFixed(1) + '" y="20">The charts\u2019 dates</text>';
      var svg = '<svg class="ww-you-mood" viewBox="0 0 ' + W0 + ' ' + H + '" role="img" aria-label="Your monthly happiness against the charts">' + band +
        '<path d="' + path('ref', false) + '" class="ww-you-ref is-avg"/><path d="' + path('ref', true) + '" class="ww-you-ref"/><path d="' + path('you') + '" class="ww-you-line"/>' +
        '<text x="30" y="' + (H - 2) + '" class="ww-axis">' + W.esc(pts[0].k) + '</text><text x="' + (W0 - 10) + '" y="' + (H - 2) + '" class="ww-axis" text-anchor="end">' + W.esc(pts[n - 1].k) + '</text>' +
        '<text x="0" y="' + Yf(hi - 0.02).toFixed(1) + '" class="ww-axis">' + Math.round(100 * (hi - 0.02)) + '%</text><text x="0" y="' + Yf(lo + 0.02).toFixed(1) + '" class="ww-axis">' + Math.round(100 * (lo + 0.02)) + '%</text></svg>';
      box.innerHTML = card('Your mood over time', 'Your happiness against ' + W.esc(cname(res.home)) + '\u2019s charts', svg +
        '<div class="ww-legend is-inline"><span><i style="--c:var(--ww-accent)"></i>Your chart songs, month by month</span><span><i style="--c:var(--ww-good)"></i>' + W.esc(cname(res.home)) + '\u2019s charts, the same month</span>' +
        (outside ? '<span><i style="--c:var(--ww-good);opacity:.5"></i>Dashed: the charts\u2019 average for that month of the year (your dates fall outside the charts)</span>' : '') + '</div>' + stat +
        (outside ? '<p class="ww-note">' + W.plural(outside, 'month') + ' of your listening fall outside the charts\u2019 dates (' + W.esc(W.fmtDate(YE.isoDay(p0))) + ' to ' + W.esc(W.fmtDate(YE.isoDay(p0 + nd - 1))) + '): there the reference is the charts\u2019 average for the same month of the year, in ' + W.esc(cname(res.home)) + '.</p>' : ''), 'ww-you-moodcard');
    });
  }

  // ------------------------------------------------------------------ you and the news
  function renderNews() {
    var box = $('[data-you-news]'), res = Y.res, dl = res.daily;
    if (!box || !dl) return;
    var desk = window.WWNews && window.WWNews.desk && window.WWNews.desk.data;
    var first = YE.isoDay(dl.first), last = YE.isoDay(dl.first + dl.minutes.length - 1);
    var stories = desk ? desk.stories.filter(function (s) { return s.end >= first && s.start <= last; }) : [];
    var covered = desk ? (desk.first <= first && desk.last >= last) : false;
    var live = W.App.mode === 'shiny';
    var tested = stories.map(function (s) {
      var a = dayNum(s.start), b = dayNum(s.end);
      var m = YE.windowTest(dl.minutes, dl.first, a, b), v = YE.windowTest(dl.valence, dl.first, a, b);
      return { s: s, m: m, v: v };
    }).filter(function (x) { return x.m || x.v; });
    // many stories, two measures each: the p-values are adjusted for all the tests (Benjamini-Hochberg)
    var ps = [];
    tested.forEach(function (x) { if (x.m) ps.push(x.m); if (x.v) ps.push(x.v); });
    var sorted = ps.slice().sort(function (a, b) { return a.p - b.p; }), run = 1;
    for (var i = sorted.length - 1; i >= 0; i--) { run = Math.min(run, sorted[i].p * sorted.length / (i + 1)); sorted[i].q = Math.min(1, run); }
    tested.sort(function (x, y) { return Math.min(x.m ? x.m.q : 1, x.v ? x.v.q : 1) - Math.min(y.m ? y.m.q : 1, y.v ? y.v.q : 1); });
    var reacted = tested.filter(function (x) { return (x.m && x.m.q <= 0.05) || (x.v && x.v.q <= 0.05); });
    var fetchBtn = '<button type="button" class="ww-btn is-' + (covered ? 'ghost' : 'primary') + ' is-sm" data-action="you-news"' + (live ? '' : ' disabled title="Needs the Shiny app: this file is a snapshot"') + '>Find the news of my years (' + W.esc(first.slice(0, 4)) + '\u2013' + W.esc(last.slice(0, 4)) + ')</button>';
    var list = tested.slice(0, 8).map(function (x) {
      var s = x.s, parts = [];
      if (x.m) parts.push('<span class="' + (x.m.q <= 0.05 ? 'is-strong' : '') + '">' + (x.m.effect > 0 ? '+' : '\u2212') + Math.abs(x.m.effect).toFixed(0) + ' min a day (p ' + x.m.p.toFixed(2) + ', adjusted ' + x.m.q.toFixed(2) + ')</span>');
      if (x.v) parts.push('<span class="' + (x.v.q <= 0.05 ? 'is-strong' : '') + '">happiness ' + (x.v.effect > 0 ? '+' : '\u2212') + Math.abs(100 * x.v.effect).toFixed(1) + ' pts (p ' + x.v.p.toFixed(2) + ', adjusted ' + x.v.q.toFixed(2) + ')</span>');
      return '<li><button type="button" class="ww-link" data-action="news-open" data-story="' + W.esc(s.id) + '">' + W.esc(s.label + ': ' + s.title) + '</button><span>' + W.esc(W.fmtDate(s.start)) + ' \u00b7 ' + parts.join(' \u00b7 ') + '</span></li>';
    }).join('');
    var head = !desk ? 'The news desk is not in this build.' :
      !stories.length ? 'No news desk story falls inside your listening dates (' + W.esc(first) + ' to ' + W.esc(last) + ').' :
      reacted.length ? 'You listened differently during ' + W.plural(reacted.length, 'story', 'stories') + ' of the news.' : 'No story of your dates stands out in your listening, once the ' + W.plural(ps.length, 'test') + ' are taken together.';
    box.innerHTML = card('You and the news', head, (list ? '<ul class="ww-news ww-you-news">' + list + '</ul>' : '') +
      '<p class="ww-note">During each story against the four weeks before it, tested on your own ordinary weeks (p: the share of your ordinary windows that moved as much). With many stories some move by chance, so p is adjusted for all the tests (Benjamini-Hochberg); blue: adjusted p 0.05 or less. ' +
      'The desk covers ' + (desk ? W.esc(desk.first) + ' to ' + W.esc(desk.last) : 'nothing') + (covered ? '.' : ': ' + (live ? 'ask the sources for your dates.' : 'the Shiny app can ask the sources for your dates.')) + '</p>' +
      '<div class="ww-nd-actions">' + fetchBtn + '</div><div class="ww-nd-fetch-out" data-you-news-out aria-live="polite"></div>');
  }
  function fetchNews() {
    var dl = Y.res && Y.res.daily;
    if (!dl || W.App.mode !== 'shiny') return;
    var first = YE.isoDay(dl.first), last = YE.isoDay(dl.first + dl.minutes.length - 1), out = $('[data-you-news-out]');
    out.innerHTML = '<p class="ww-empty ww-ex-busy"><i></i>Asking the sources for ' + W.esc(first) + ' to ' + W.esc(last) + '\u2026 (a few minutes for long histories)</p>';
    W.App.transport.request('news-interval', { from: first, to: last }).then(function (r) {
      var st = W.rows(r.status);
      if (r.news && window.WWNews) { window.WWNews.desk.data = null; window.WWNews.replace(r.news); }
      renderNews();
      var o2 = $('[data-you-news-out]');
      if (o2) o2.innerHTML = '<ul class="ww-nd-status">' + st.map(function (x) { return '<li class="is-' + (x.ok ? 'ok' : 'fail') + '"><b>' + W.esc(x.id) + '</b> ' + W.esc(x.message) + '</li>'; }).join('') + '</ul>';
    }, function (e) { out.innerHTML = '<p class="ww-form-error">' + W.esc(e.message) + '</p>'; });
  }

  // ------------------------------------------------------------------ a made-up history (2022-2025)
  // Chart songs of the page (with their Spotify ids and sound), a few songs that never charted and a
  // podcast; Brazil with trips; happier songs in December; a seeded generator, so it is the same every time.
  function example(cat) {
    var seed = 20220601, rnd = function () { seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648; };
    var tr = (W.App.data.periods.all || W.App.data.periods[W.App.meta.default_period]).tracks.filter(function (t) { return /^[0-9A-Za-z]{22}$/.test(String(t.sid || '')); }).slice(0, 120);
    if (!tr.length) return null;
    // a song can be played from its release: from its first day on a chart (a little earlier for songs that
    // charted well after the charts began: the fan finds), else from the start of its release year
    var c0 = cat ? dayNum(cat.start) : null;
    tr.forEach(function (t) {
      var i = cat ? cat.sids.get(YE.hash(t.sid)) : undefined, f = i !== undefined ? cat.first(i) : null;
      var y0 = t.year ? dayNum(t.year + '-01-01') : dayNum('2015-01-01');
      t._from = f != null && f > 14 ? Math.max(y0, c0 + f - Math.floor(rnd() * 45)) : f != null ? Math.min(y0, c0 + f) : y0;
    });
    var happy = tr.slice().sort(function (a, b) { return b.valence - a.valence; }).slice(0, 30);
    var indie = [['Quiet Harbour', 'The Lanterns'], ['Paper Moons', 'Ana Lu'], ['Ninety Nine Rooms', 'Kite Season'], ['Salt & Cedar', 'Marrow']];
    var pad = function (n) { return (n < 10 ? '0' : '') + n; }, files = {}, f0 = dayNum('2022-06-01'), f1 = dayNum('2025-12-20');
    for (var d = f0; d <= f1; d++) {
      var iso = YE.isoDay(d), mon = +iso.slice(5, 7), wd = (d + 4) % 7, n = Math.floor(rnd() * (wd === 0 || wd === 6 ? 22 : 14));
      var cc = iso >= '2023-07-10' && iso <= '2023-07-24' ? 'PT' : iso >= '2024-10-02' && iso <= '2024-10-12' ? 'JP' : iso >= '2025-03-14' && iso <= '2025-03-21' ? 'US' : 'BR';
      var yearFile = 'Streaming_History_Audio_' + iso.slice(0, 4) + '.json';
      var list = files[yearFile] = files[yearFile] || [];
      for (var k = 0; k < n; k++) {
        var secs = 9 * 3600 + Math.floor(rnd() * 15 * 3600), ts = iso + 'T' + pad(Math.floor(secs / 3600)) + ':' + pad(Math.floor(secs / 60) % 60) + ':' + pad(secs % 60) + 'Z';
        var r = rnd(), rec;
        if (r < 0.06) {
          rec = { ts: ts, ms_played: 600000 + Math.floor(rnd() * 1800000), conn_country: cc, master_metadata_track_name: null, master_metadata_album_artist_name: null,
                  episode_name: 'Episode ' + (1 + Math.floor(rnd() * 200)), episode_show_name: 'The Weekly Sound', reason_start: 'clickrow', reason_end: 'endplay', shuffle: false, skipped: null };
        } else if (r < 0.16) {
          var s = indie[Math.floor(rnd() * indie.length)];
          rec = { ts: ts, ms_played: 150000 + Math.floor(rnd() * 60000), conn_country: cc, master_metadata_track_name: s[0], master_metadata_album_artist_name: s[1],
                  spotify_track_uri: 'spotify:local:' + encodeURIComponent(s[1]) + '::' + encodeURIComponent(s[0]) + ':180', reason_start: 'trackdone', reason_end: 'trackdone', shuffle: rnd() < 0.3, skipped: false };
        } else {
          var pool = ((mon === 12 && rnd() < 0.6) ? happy : tr).filter(function (x) { return x._from <= d; });
          if (!pool.length) continue;
          var t = pool[Math.floor(Math.pow(rnd(), 1.6) * pool.length)], full = rnd() > 0.2;
          rec = { ts: ts, ms_played: full ? Math.round((t.dur || 200) * 1000) : 3000 + Math.floor(rnd() * 40000), conn_country: cc,
                  master_metadata_track_name: t.name, master_metadata_album_artist_name: String(t.artists).split(', ')[0], master_metadata_album_album_name: t.album || null,
                  spotify_track_uri: 'spotify:track:' + t.sid, reason_start: rnd() < 0.35 ? 'clickrow' : 'trackdone', reason_end: full ? 'trackdone' : 'fwdbtn',
                  shuffle: rnd() < 0.3, skipped: !full };
        }
        rec.username = 'example'; rec.platform = rnd() < 0.7 ? 'android' : rnd() < 0.5 ? 'OS X 14.4.1 [arm 2]' : 'web_player windows 10;chrome 124.0.0.0;desktop';
        rec.ip_addr = '192.0.2.' + (1 + (d % 200)); rec.offline = rnd() < 0.05; rec.incognito_mode = false;
        list.push(rec);
      }
    }
    var enc = new TextEncoder();
    return Object.keys(files).sort().map(function (name) { return { name: name, bytes: enc.encode(JSON.stringify(files[name], null, 1)) }; });
  }

  // ------------------------------------------------------------------ wiring
  function readFiles(list) {
    var fs = Array.prototype.slice.call(list || []);
    if (!fs.length) return;
    var max = W.App.data.eda.rules.limits.json_bytes;
    Promise.all(fs.map(function (f) {
      return new Promise(function (resolve) {
        var zip = /\.zip$/i.test(f.name), lim = zip ? 2 * ZIP_TOTAL : max + 1;
        if (f.size > lim) { resolve({ name: f.name, bytes: new Uint8Array(0), error: 'larger than ' + Math.round(lim / 1e6) + ' MB' }); return; }
        var rd = new FileReader();
        rd.onload = function () { resolve({ name: f.name, bytes: new Uint8Array(rd.result) }); };
        rd.onerror = function () { resolve({ name: f.name, bytes: new Uint8Array(0), error: 'could not be read' }); };
        rd.readAsArrayBuffer(f);
      });
    })).then(accept);
  }
  function init(api) {
    W = api; YE = window.WWYou; EDA = window.WWEda;
    if (!YE || !EDA || !W.App.data.you || W.App.data.you.catalogue === 'none') return;
    W.App.data.you.json_bytes_max = W.App.data.eda.rules.limits.json_bytes;
    var drop = $('[data-you-drop]'), file = $('[data-you-file]');
    if (!drop) return;
    var mopt = $('[data-you-media-opt]');
    if (mopt && W.App.mode !== 'shiny') mopt.hidden = true;
    file.addEventListener('change', function () { readFiles(file.files); file.value = ''; });
    ['dragenter', 'dragover'].forEach(function (t) { drop.addEventListener(t, function (e) { e.preventDefault(); drop.classList.add('is-over'); }); });
    ['dragleave', 'drop'].forEach(function (t) { drop.addEventListener(t, function (e) { e.preventDefault(); drop.classList.remove('is-over'); }); });
    drop.addEventListener('drop', function (e) { if (e.dataTransfer && e.dataTransfer.files.length) readFiles(e.dataTransfer.files); });
    W.App.actions['you-example'] = function () {
      var go = function (cat) { var fs = example(cat); if (!fs) { W.toast('This build has no chart songs with Spotify ids'); return; } accept(fs); };
      catalogue().then(go, function () { go(null); });
    };
    W.App.actions['you-news'] = fetchNews;
    W.App.segHandlers.youyear = function (v) { Y.year = v; renderTops(); };
    $('[data-you-home]').addEventListener('change', function () { if (Y.rows) analyse(); });
    window.WWYouApp = { state: Y, accept: accept, example: example, analyse: analyse };
  }

  window.WWModules = (window.WWModules || []).concat([{ name: 'you', init: init }]);
})();
