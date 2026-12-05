/* WorldWrapped "You" engine: your Spotify streaming history, read and summarised in the browser (the
 * twin of ww_you_read(), ww_you_summary() and ww_build_catalogue() in R/you.R, which the tests check it
 * against). Files are parsed with the Explore chapter's JSON reader (eda-engine.js: size, encoding,
 * JSON syntax, depth and key checks), then only the listening fields are kept: IP addresses, user names
 * and user agents are never read. Nothing is evaluated; every string is escaped by the page.
 * Pure functions, no DOM; runs in Node for the tests. Host-safe (DLV-06): ASCII only. */
(function (root) {
  'use strict';

  var PLAY_MS = 30000;                       // Spotify counts a stream as a play from 30 seconds

  // ---------------------------------------------------------------- recognising songs (R: ww_you_norm())
  function makeFold(from, to) {
    var m = new Map(), a = Array.from(from), b = Array.from(to);
    a.forEach(function (c, i) { m.set(c, b[i]); });
    return m;
  }
  var FEAT_RE = /\s*[(\[](?:feat\.?|ft\.?|with)\s[^)\]]*[)\]]/g;
  var PUNCT_RE;
  try { PUNCT_RE = new RegExp('[\\p{P}\\p{S}\\s]+', 'gu'); } catch (e) { PUNCT_RE = /[\s!-\/:-@\[-`{-~]+/g; }
  function norm(x, fold) {
    var s = String(x == null ? '' : x).toLowerCase(), out = '';
    for (var ch of s) out += fold.has(ch) ? fold.get(ch) : ch;
    return out.replace(FEAT_RE, '').replace(PUNCT_RE, '');
  }
  function key(title, artist, fold) { return norm(title, fold) + '|' + norm(artist, fold); }
  function hash(s) {
    var h1 = 7, h2 = 11;
    for (var ch of String(s)) {
      var cp = ch.codePointAt(0);
      h1 = (h1 * 131 + cp) % 2147483647;
      h2 = (h2 * 137 + cp) % 2147483629;
    }
    return h1 + ':' + h2;
  }

  // ---------------------------------------------------------------- the catalogue (R: ww_build_catalogue())
  function b64(s) {
    if (typeof atob === 'function') { var bin = atob(s), u = new Uint8Array(bin.length); for (var i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return u; }
    return new Uint8Array(Buffer.from(s, 'base64'));
  }
  function u32s(s) { var b = b64(s), n = b.length / 4, out = new Array(n); for (var i = 0; i < n; i++) out[i] = b[4 * i] + 256 * b[4 * i + 1] + 65536 * b[4 * i + 2] + 16777216 * b[4 * i + 3]; return out; }
  function decodeCatalogue(c) {
    var n = c.n, feat = b64(c.feat), first = b64(c.first), k1 = u32s(c.key1), k2 = u32s(c.key2);
    var keys = new Map(), sids = new Map();
    for (var i = 0; i < n; i++) { var k = k1[i] + ':' + k2[i]; if (!keys.has(k)) keys.set(k, i); }
    if (c.sid1) {
      var s1 = u32s(c.sid1), s2 = u32s(c.sid2), sx = u32s(c.sidx);
      for (var j = 0; j < s1.length; j++) sids.set(s1[j] + ':' + s2[j], sx[j]);
    }
    return {
      n: n, codes: [].concat(c.codes), start: c.start, feat: feat, best: b64(c.best), reach: b64(c.reach), bits: b64(c.bits),
      year: c.year ? b64(c.year) : null,
      nb: Math.ceil(c.codes.length / 8), keys: keys, sids: sids,
      first: function (i) { var v = first[2 * i] + 256 * first[2 * i + 1]; return v === 65535 ? null : v; },
      feature: function (i, f) { var v = feat[6 * i + f]; return v === 255 ? NaN : f === 5 ? v + 40 : v / 254; },
      charted: function (i, ci) { return (this.bits[i * this.nb + (ci >> 3)] >> (ci & 7)) & 1; }
    };
  }

  // ---------------------------------------------------------------- reading files (R: ww_you_read())
  var TIME_RE = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?Z?$/;
  function seconds(s) {
    var m = TIME_RE.exec(String(s || ''));
    if (!m) return NaN;
    return Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], m[6] ? +m[6] : 0) / 1000;
  }
  // which kind of file, from its columns
  function kindOf(h) {
    if (h.indexOf('ts') >= 0 && h.indexOf('ms_played') >= 0) return 'extended';
    if (h.indexOf('endTime') >= 0 && h.indexOf('msPlayed') >= 0) return h.indexOf('podcastName') >= 0 || h.indexOf('episodeName') >= 0 ? 'account-podcast' : 'account';
    return null;
  }
  // table: the output of WWEda.jsonTable(); returns { kind, rows } with one object per stream
  function fromTable(table) {
    var h = table.header, kind = kindOf(h);
    if (!kind) return { kind: null, rows: [] };
    var col = function (name) { var j = h.indexOf(name); return j >= 0 ? table.cols[j] : null; };
    var pick = function () { for (var i = 0; i < arguments.length; i++) { var c = col(arguments[i]); if (c) return c; } return null; };
    var ts = pick('ts', 'endTime'), ms = pick('ms_played', 'msPlayed'), tr = pick('master_metadata_track_name', 'trackName'),
        ar = pick('master_metadata_album_artist_name', 'artistName'), al = pick('master_metadata_album_album_name'), uri = pick('spotify_track_uri'),
        ep = pick('episode_name', 'episodeName'), sh = pick('episode_show_name', 'podcastName'), cc = pick('conn_country'), pf = pick('platform'),
        rs = pick('reason_start'), re = pick('reason_end'), shu = pick('shuffle'), sk = pick('skipped'), off = pick('offline'), inc = pick('incognito_mode');
    var g = function (c, i) { return c ? c[i] : ''; };
    var b = function (c, i) { var v = c ? c[i] : ''; return v === '1' ? 1 : v === '0' ? 0 : -1; };
    var rows = [];
    for (var i = 0; i < table.n; i++) {
      var t = seconds(ts[i]), m = Number(ms[i]);
      if (!(t === t) || ms[i] === '' || !(m === m)) continue;
      rows.push({ t: t, ms: m, track: g(tr, i), artist: g(ar, i), album: g(al, i), uri: g(uri, i), episode: g(ep, i), show: g(sh, i),
                  country: String(g(cc, i)).toUpperCase(), platform: g(pf, i), rs: g(rs, i), re: g(re, i),
                  shuffle: b(shu, i), skipped: b(sk, i), offline: b(off, i), incognito: b(inc, i) });
    }
    return { kind: kind, rows: rows };
  }
  // all files' streams, repeated streams kept once, in time order; kind: music, podcast or other
  function combine(lists) {
    var seen = new Set(), out = [];
    lists.forEach(function (rows) {
      rows.forEach(function (r) {
        var k = r.t + '|' + (r.uri || r.track + '\u001f' + r.artist) + '|' + r.ms;
        if (seen.has(k)) return;
        seen.add(k);
        r.kind = r.episode || (r.show && !r.track) ? 'podcast' : r.track || r.uri ? 'music' : 'other';
        r.day = Math.floor(r.t / 86400);
        out.push(r);
      });
    });
    out.sort(function (a, b) { return a.t - b.t; });
    return out;
  }

  // ---------------------------------------------------------------- the summary (R: ww_you_summary())
  function isoDay(d) { return new Date(d * 86400000).toISOString().slice(0, 10); }
  function rate(xs) { var n = 0, k = 0; xs.forEach(function (v) { if (v >= 0) { n++; k += v; } }); return n ? k / n : NaN; }
  function tally(rows, keyFn, labelFn) {
    var m = new Map();
    rows.forEach(function (r) {
      var k = keyFn(r); if (!k) return;
      var e = m.get(k); if (!e) { e = { key: k, label: labelFn(r), ms: 0, plays: 0, first: r.day, uri: r.uri }; m.set(k, e); }
      e.ms += r.ms; if (r.ms >= PLAY_MS) e.plays++;
    });
    return Array.from(m.values()).sort(function (a, b) { return b.ms - a.ms || b.plays - a.plays || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0); });
  }
  var trackKey = function (r) { return r.uri || r.track + ' \u2014 ' + r.artist; };
  function summary(rows, offsets) {
    var mus = rows.filter(function (r) { return r.kind === 'music'; });
    var pods = rows.filter(function (r) { return r.kind === 'podcast'; });
    var days = Array.from(new Set(rows.map(function (r) { return r.day; }))).sort(function (a, b) { return a - b; });
    var streak = days.length ? 1 : 0, run = 1, bestEnd = days[0];
    for (var i = 1; i < days.length; i++) { run = days[i] === days[i - 1] + 1 ? run + 1 : 1; if (run > streak) { streak = run; bestEnd = days[i]; } }
    var sum = function (a) { return a.reduce(function (s, r) { return s + r.ms; }, 0); };
    var countries = tally(rows.filter(function (r) { return r.country; }), function (r) { return r.country; }, function (r) { return r.country; });
    var cstreams = {}; rows.forEach(function (r) { if (r.country) cstreams[r.country] = (cstreams[r.country] || 0) + 1; });
    var cdays = {}; rows.forEach(function (r) { if (r.country) { (cdays[r.country] = cdays[r.country] || new Set()).add(r.day); } });
    // local hour and weekday (the country's usual offset from UTC; UTC when the file has no country)
    var heat = []; for (var w = 0; w < 7; w++) heat.push(new Array(24).fill(0));
    mus.forEach(function (r) {
      var off = r.country && offsets && offsets[r.country] != null ? offsets[r.country] : 0;
      var lt = r.t + off * 3600, d = Math.floor(lt / 86400), hr = Math.floor((lt - d * 86400) / 3600);
      heat[(d + 4) % 7][hr] += r.ms;                    // 1970-01-01 was a Thursday: 0 = Sunday
    });
    var months = {}; mus.forEach(function (r) { var k = isoDay(r.day).slice(0, 7); months[k] = (months[k] || 0) + r.ms; });
    var years = {}; rows.forEach(function (r) { var k = isoDay(r.day).slice(0, 4); years[k] = (years[k] || 0) + r.ms; });
    var byPlat = tally(rows.filter(function (r) { return r.platform; }), function (r) { return platformOf(r.platform); }, function (r) { return platformOf(r.platform); });
    var starts = tally(mus.filter(function (r) { return r.rs; }), function (r) { return r.rs; }, function (r) { return r.rs; });
    var artistsSeen = new Map(); mus.forEach(function (r) { if (r.artist && !artistsSeen.has(r.artist)) artistsSeen.set(r.artist, r.day); });
    var newArtists = {}; artistsSeen.forEach(function (d) { var k = isoDay(d).slice(0, 7); newArtists[k] = (newArtists[k] || 0) + 1; });
    var skip = mus.map(function (r) { return r.skipped >= 0 ? r.skipped : r.re === 'fwdbtn' ? 1 : r.re ? 0 : -1; });
    return {
      totals: { streams: rows.length, plays: rows.filter(function (r) { return r.ms >= PLAY_MS; }).length, hours: sum(rows) / 3.6e6,
                music_hours: sum(mus) / 3.6e6, podcast_hours: sum(pods) / 3.6e6, first: days.length ? isoDay(days[0]) : null,
                last: days.length ? isoDay(days[days.length - 1]) : null, days: days.length,
                tracks: new Set(mus.map(trackKey)).size, artists: new Set(mus.map(function (r) { return r.artist; }).filter(Boolean)).size,
                span_days: days.length ? days[days.length - 1] - days[0] + 1 : 0 },
      top_tracks: tally(mus, trackKey, function (r) { return r.track + ' \u2014 ' + r.artist; }).slice(0, 50),
      top_artists: tally(mus, function (r) { return r.artist; }, function (r) { return r.artist; }).slice(0, 50),
      top_albums: tally(mus.filter(function (r) { return r.album; }), function (r) { return r.album + '\u001f' + r.artist; }, function (r) { return r.album + ' \u2014 ' + r.artist; }).slice(0, 10),
      top_shows: tally(pods, function (r) { return r.show; }, function (r) { return r.show; }).slice(0, 10),
      habits: { skipped: rate(skip), shuffle: rate(mus.map(function (r) { return r.shuffle; })),
                offline: rate(mus.map(function (r) { return r.offline; })), incognito: rate(mus.map(function (r) { return r.incognito; })) },
      countries: countries.map(function (c) { return { code: c.key, hours: c.ms / 3.6e6, streams: cstreams[c.key], days: cdays[c.key].size }; }),
      streak: streak, streak_end: streak ? isoDay(bestEnd) : null,
      heat: heat, months: months, years: years, platforms: byPlat, starts: starts, new_artists: newArtists,
      has_country: rows.some(function (r) { return r.country; }), has_flags: mus.some(function (r) { return r.shuffle >= 0 || r.skipped >= 0; })
    };
  }
  function platformOf(p) {
    var s = String(p).toLowerCase();
    if (/android/.test(s)) return 'Android';
    if (/ios|iphone|ipad/.test(s)) return 'iPhone or iPad';
    if (/windows/.test(s)) return 'Windows';
    if (/os ?x|mac/.test(s)) return 'Mac';
    if (/linux/.test(s)) return 'Linux';
    if (/web.?player|browser|chrome|firefox|safari|edge/.test(s)) return 'Web player';
    if (/cast|sonos|speaker|echo|alexa|google home|nest/.test(s)) return 'Speakers';
    if (/tv|roku|fire|tizen|webos|playstation|xbox|ps4|ps5/.test(s)) return 'TV or console';
    if (/car|auto|carplay|tesla/.test(s)) return 'Car';
    if (/watch|wear/.test(s)) return 'Watch';
    return 'Other';
  }

  // ---------------------------------------------------------------- you and the charts
  // which catalogue song each music stream is (-1: never charted), by Spotify id, else title and artist
  function match(rows, cat, fold) {
    var memo = new Map();
    return rows.map(function (r) {
      if (r.kind !== 'music') return -1;
      var mk = r.uri + '\u001f' + r.track + '\u001f' + r.artist;
      if (memo.has(mk)) return memo.get(mk);
      var i = -1, id = String(r.uri || '').replace(/^spotify:track:/, '');
      if (id) { var s = cat.sids.get(hash(id)); if (s !== undefined) i = s; }
      if (i < 0) { var k = cat.keys.get(hash(key(r.track, r.artist, fold))); if (k !== undefined) i = k; }
      memo.set(mk, i);
      return i;
    });
  }
  var FEATS = ['valence', 'energy', 'danceability', 'acousticness', 'speechiness', 'tempo'];
  function charts(rows, idx, cat, home) {
    var musMs = 0, mMs = 0, homeMs = 0, prof = FEATS.map(function () { return [0, 0]; });
    var hc = cat.codes.indexOf(home), byCountry = new Float64Array(cat.codes.length), songs = new Map();
    rows.forEach(function (r, k) {
      if (r.kind !== 'music') return;
      musMs += r.ms;
      var i = idx[k];
      if (i < 0) return;
      mMs += r.ms;
      for (var f = 0; f < 6; f++) { var v = cat.feature(i, f); if (v === v) { prof[f][0] += v * r.ms; prof[f][1] += r.ms; } }
      if (hc >= 0 && cat.charted(i, hc)) homeMs += r.ms;
      // taste twins: each song's minutes shared among the countries where it charted, so a local hit
      // points at its country and a worldwide hit at none in particular
      var reach = cat.reach[i] || 0, w = reach ? r.ms / reach : 0;
      for (var c = 0; c < cat.codes.length; c++) if (cat.charted(i, c)) byCountry[c] += w;
      var e = songs.get(i); if (!e) { e = { i: i, ms: 0, plays: 0, firstDay: r.day, label: r.track + ' \u2014 ' + r.artist, uri: r.uri }; songs.set(i, e); }
      e.ms += r.ms; if (r.ms >= PLAY_MS) e.plays++;
    });
    var start = Math.round(Date.parse(cat.start + 'T00:00:00Z') / 864e5);
    // early finds: songs you played before they first entered any Top 50; only new songs (released at
    // most a year before they charted: not seasonal returns like Christmas songs) that entered after the
    // charts' data began (in the first two weeks they could have been charting already)
    var early = Array.from(songs.values()).map(function (e) {
      var f = cat.first(e.i);
      if (f == null || f < 14) return null;
      var yr = cat.year ? cat.year[e.i] : 255, fy = new Date((start + f) * 864e5).getUTCFullYear();
      if (yr !== 255 && 1900 + yr < fy - 1) return null;
      return { label: e.label, uri: e.uri, ahead: start + f - e.firstDay, you: isoDay(e.firstDay), charted: isoDay(start + f), plays: e.plays };
    }).filter(function (e) { return e && e.ahead > 0 && e.plays >= 2; }).sort(function (a, b) { return b.ahead - a.ahead; });
    // against a typical chart song: the share of a random catalogue song's weight that lands in each
    // country, so countries with many local hits (big expected shares) are not favoured for that alone
    if (!cat.expected) {
      var ex = new Float64Array(cat.codes.length), nn = 0;
      for (var s = 0; s < cat.n; s++) {
        var rr = cat.reach[s]; if (!rr) continue; nn++;
        for (var c2 = 0; c2 < cat.codes.length; c2++) if (cat.charted(s, c2)) ex[c2] += 1 / rr;
      }
      cat.expected = Array.from(ex, function (v) { return nn ? v / nn : 0; });
    }
    var twins = cat.codes.map(function (c, j) {
      var share = mMs ? byCountry[j] / mMs : 0;
      return { code: c, share: share, lift: cat.expected[j] ? share / cat.expected[j] : 0 };
    }).filter(function (t) { return t.share >= 0.005; }).sort(function (a, b) { return b.lift - a.lift; });
    var hits = Array.from(songs.values()).sort(function (a, b) { return b.ms - a.ms; }).slice(0, 10).map(function (e) {
      return { label: e.label, uri: e.uri, best: cat.best[e.i], reach: cat.reach[e.i], minutes: e.ms / 60000 };
    });
    var profile = {}; FEATS.forEach(function (f, j) { profile[f] = prof[j][1] ? prof[j][0] / prof[j][1] : NaN; });
    return { matched: musMs ? mMs / musMs : NaN, matched_songs: songs.size, home: home, home_share: musMs && hc >= 0 ? homeMs / musMs : NaN,
             profile: profile, twins: twins.slice(0, 8), early: early.slice(0, 8), n_early: early.length, hits: hits };
  }

  // ---------------------------------------------------------------- your days (for the comparisons)
  // One value per day from `first` to `last`: music minutes, and the minute-weighted happiness and
  // energy of the charted songs you played (NaN on days without any).
  function daily(rows, idx, cat, first, last) {
    var n = last - first + 1, min = new Float64Array(n), v = new Float64Array(n), e = new Float64Array(n), w = new Float64Array(n);
    rows.forEach(function (r, k) {
      if (r.kind !== 'music') return;
      var d = r.day - first; if (d < 0 || d >= n) return;
      min[d] += r.ms / 60000;
      var i = idx[k]; if (i < 0) return;
      var a = cat.feature(i, 0), b = cat.feature(i, 1);
      if (a === a && b === b) { v[d] += a * r.ms; e[d] += b * r.ms; w[d] += r.ms; }
    });
    var out = { first: first, minutes: Array.from(min), valence: [], energy: [] };
    for (var d = 0; d < n; d++) { out.valence.push(w[d] ? v[d] / w[d] : NaN); out.energy.push(w[d] ? e[d] / w[d] : NaN); }
    return out;
  }
  // A story window against the days before it, tested on your own other windows (same length, same
  // weekday, not touching the story): like the Events lab, with your series instead of the charts'.
  function windowTest(series, first, start, end, baseline) {
    baseline = baseline || 28;
    var n = series.length, s = start - first, e = end - first, len = e - s + 1;
    var mean = function (a, b) { var t = 0, k = 0; for (var i = Math.max(0, a); i <= Math.min(n - 1, b); i++) { var x = series[i]; if (x === x) { t += x; k++; } } return k ? t / k : NaN; };
    var eff = function (a) { return mean(a, a + len - 1) - mean(a - baseline, a - 1); };
    if (s - baseline < 0 || e >= n) return null;
    var obs = eff(s), pl = [];
    for (var a = ((s % 7) + 7) % 7; a + len - 1 < n; a += 7) {
      if (a - baseline < 0 || Math.abs(a - s) < len + baseline) continue;
      var x = eff(a); if (x === x) pl.push(x);
    }
    if (!(obs === obs) || pl.length < 5) return null;
    var more = pl.filter(function (x) { return Math.abs(x) >= Math.abs(obs); }).length;
    return { effect: obs, before: mean(s - baseline, s - 1), during: mean(s, e), p: (1 + more) / (1 + pl.length), n: pl.length };
  }

  var api = { PLAY_MS: PLAY_MS, makeFold: makeFold, norm: norm, key: key, hash: hash, decodeCatalogue: decodeCatalogue, seconds: seconds,
              kindOf: kindOf, fromTable: fromTable, combine: combine, summary: summary, platformOf: platformOf, match: match,
              charts: charts, daily: daily, windowTest: windowTest, isoDay: isoDay, FEATS: FEATS };
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.WWYou = api;
})(typeof window !== 'undefined' ? window : null);
