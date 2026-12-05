/* WorldWrapped events engine: the browser twin of R/events.R (ww_panel_decode(), ww_event_markets(),
 * ww_event_effect(), ww_verdict()). Pure functions, no DOM: it runs in the page and in Node, where the
 * tests check it against R (tests/testthat/test-events.R). Indices are 1-based like the R code, so the
 * two read line by line. Host-safe (DLV-06): ASCII only. */
(function (root) {
  'use strict';

  function b64bytes(b64) {
    if (typeof atob === 'function') {
      var bin = atob(b64), out = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
      return out;
    }
    return new Uint8Array(Buffer.from(b64, 'base64'));
  }
  function u16(b64) {
    var bytes = b64bytes(b64), n = bytes.length >> 1, out = new Uint16Array(n);
    for (var i = 0; i < n; i++) out[i] = bytes[2 * i] | (bytes[2 * i + 1] << 8);   // little-endian
    return out;
  }

  function rows(df) {                        // data frames travel as columns (R: ww_to_json)
    if (Array.isArray(df)) return df;
    var keys = Object.keys(df || {}), n = keys.length ? df[keys[0]].length : 0, out = [];
    for (var i = 0; i < n; i++) { var r = {}; keys.forEach(function (k) { r[k] = df[k][i]; }); out.push(r); }
    return out;
  }

  // enc: ww_panel_encode() -> { start, days, codes, metrics: [{key, scale, ...}], values: {key: b64}, top1: b64 }
  function decodePanel(enc) {
    var nd = enc.days, nm = enc.codes.length, values = {}, metrics = rows(enc.metrics);
    metrics.forEach(function (m) {
      var q = u16(enc.values[m.key]), v = new Float64Array(nd * nm);
      for (var i = 0; i < v.length; i++) v[i] = q[i] === 65535 ? NaN : q[i] / 65534 * m.scale;
      values[m.key] = v;
    });
    var p = enc.start.split('-');
    return {
      start: Date.UTC(+p[0], +p[1] - 1, +p[2]), days: nd, codes: enc.codes, nm: nm,
      metrics: metrics, values: values, top1: u16(enc.top1)
    };
  }

  function dayIndex(panel, iso) {            // 1-based, like R: as.integer(date - dates[1]) + 1
    var p = String(iso).split('-');
    return Math.round((Date.UTC(+p[0], +p[1] - 1, +p[2]) - panel.start) / 86400000) + 1;
  }
  function isoDay(panel, i) { return new Date(panel.start + (i - 1) * 86400000).toISOString().slice(0, 10); }

  // "ALL", country codes, or region tokens ("region:Europe"); regionOf: code -> region name
  function marketsFor(places, codes, regionOf) {
    var tok = String(places || '').toUpperCase().trim().split(/[ ,;]+/).filter(Boolean);
    if (!tok.length || tok.indexOf('ALL') >= 0) return codes.slice();
    var regions = tok.filter(function (t) { return t.indexOf('REGION:') === 0; }).map(function (t) { return t.slice(7).replace(/_/g, ' '); });
    return codes.filter(function (c) {
      return tok.indexOf(c) >= 0 || regions.indexOf(String((regionOf && regionOf[c]) || '').toUpperCase()) >= 0;
    });
  }

  function wmean(g, a, b) {                  // mean of g[a..b] (1-based), ignoring NaN
    var s = 0, n = 0;
    for (var t = a; t <= b; t++) { var v = g[t - 1]; if (v === v) { s += v; n++; } }
    return n ? s / n : NaN;
  }
  function gmean(X, nd, idx) {               // a group's daily value: the mean of its markets that day
    var out = new Float64Array(nd);
    for (var t = 0; t < nd; t++) {
      if (!idx.length) { out[t] = NaN; continue; }
      var s = 0, n = 0;
      for (var k = 0; k < idx.length; k++) { var v = X[(idx[k] - 1) * nd + t]; if (v === v) { s += v; n++; } }
      out[t] = n ? s / n : NaN;
    }
    return out;
  }
  function sd(x) {
    var n = x.length; if (n < 2) return NaN;
    var m = 0; for (var i = 0; i < n; i++) m += x[i]; m /= n;
    var s = 0; for (i = 0; i < n; i++) s += (x[i] - m) * (x[i] - m);
    return Math.sqrt(s / (n - 1));
  }

  // The experiment (see R/events.R for the method). opts: { baseline: 28, step: 7, margin: 14, regionOf }
  function effect(panel, start, end, places, opts) {
    opts = opts || {};
    var baseline = opts.baseline || 28, step = opts.step || 7, margin = opts.margin == null ? 14 : opts.margin;
    var nd = panel.days, codes = panel.codes;
    var s = dayIndex(panel, start), e = dayIndex(panel, end);
    if (!(e >= s)) throw new Error('the event needs a start date on or before its end date');
    if (s - baseline < 1 || e > nd) throw new Error('the event must fall between ' + isoDay(panel, 1 + baseline) + ' and ' + isoDay(panel, nd) + ' (to leave ' + baseline + ' days of baseline)');
    var treated = marketsFor(places, codes, opts.regionOf);
    if (!treated.length) throw new Error('no country matches the places of this event');
    var control = codes.filter(function (c) { return treated.indexOf(c) < 0; });
    var ti = treated.map(function (c) { return codes.indexOf(c) + 1; }), ci = control.map(function (c) { return codes.indexOf(c) + 1; });
    var len = e - s + 1, starts = [];
    for (var a = s % step; a <= nd; a += step) {
      if (a - baseline >= 1 && a + len - 1 <= nd && Math.abs(a - s) >= len + baseline) starts.push(a);
    }
    var res = {}, keys = (opts.metrics || panel.metrics.map(function (m) { return m.key; }));
    keys.forEach(function (key) {
      var X = panel.values[key];
      var gT = gmean(X, nd, ti), gC = gmean(X, nd, ci);
      var eff = function (a) {
        var b = a + len - 1, ct = wmean(gT, a, b) - wmean(gT, a - baseline, a - 1);
        if (!ci.length) return ct;
        return ct - (wmean(gC, a, b) - wmean(gC, a - baseline, a - 1));
      };
      var obs = eff(s), plAll = starts.map(eff), pl = plAll.filter(function (v) { return v === v; });
      var sdp = pl.length > 2 ? sd(pl) : NaN;
      var perMarket = codes.map(function (c, m) {
        var col = X.subarray(m * nd, (m + 1) * nd);
        return wmean(col, s, e) - wmean(col, s - baseline, s - 1);
      });
      var ge = 0; pl.forEach(function (v) { if (Math.abs(v) >= Math.abs(obs)) ge++; });
      res[key] = {
        metric: key,
        treated_before: wmean(gT, s - baseline, s - 1), treated_during: wmean(gT, s, e),
        control_before: ci.length ? wmean(gC, s - baseline, s - 1) : NaN,
        control_during: ci.length ? wmean(gC, s, e) : NaN,
        effect: obs, placebo_sd: sdp, z: (sdp === sdp && sdp !== 0) ? obs / sdp : NaN,
        p: (obs !== obs || !pl.length) ? NaN : (1 + ge) / (1 + pl.length),
        n_placebo: pl.length, placebo: plAll, per_market: perMarket, series_treated: gT, series_control: gC
      };
    });
    // family-wise (max-statistic) test across the measures
    var maxpl = starts.map(function (a, w) {
      var best = NaN;
      keys.forEach(function (k) {
        var r = res[k];
        if (!(r.placebo_sd === r.placebo_sd) || r.placebo_sd === 0) return;
        var v = Math.abs(r.placebo[w] / r.placebo_sd);
        if (v === v && !(best >= v)) best = v;
      });
      return best;
    }).filter(function (v) { return v === v; });
    var mz = NaN;
    keys.forEach(function (k) { var z = Math.abs(res[k].z); if (z === z && !(mz >= z)) mz = z; });
    var ge2 = 0; maxpl.forEach(function (v) { if (v >= mz) ge2++; });
    return {
      start: start, end: end, baseline: baseline, treated: treated, control: control, metrics: res,
      family: { max_z: mz, n: maxpl.length, p: (mz !== mz || !maxpl.length) ? NaN : (1 + ge2) / (1 + maxpl.length) },
      from: Math.max(1, s - baseline - 7), to: Math.min(nd, e + margin), s: s, e: e
    };
  }

  function verdict(p) { return !(p === p) ? 'none' : p <= 0.05 ? 'clear' : p <= 0.10 ? 'weak' : 'none'; }

  function headline(res) {
    var best = null;
    Object.keys(res.metrics).forEach(function (k) {
      var z = Math.abs(res.metrics[k].z);
      if (z === z && (!best || z > Math.abs(best.z))) best = res.metrics[k];
    });
    if (!best) best = res.metrics[Object.keys(res.metrics)[0]];
    return { metric: best.metric, effect: best.effect, z: best.z, p: best.p, p_family: res.family.p, verdict: verdict(res.family.p) };
  }

  // Songs at #1 during the event in the affected countries: track id -> country-days at #1
  function numberOnes(panel, res, n) {
    var nd = panel.days, counts = {};
    res.treated.forEach(function (c) {
      var m = panel.codes.indexOf(c);
      for (var t = res.s; t <= res.e; t++) { var id = panel.top1[m * nd + t - 1]; if (id) counts[id] = (counts[id] || 0) + 1; }
    });
    return Object.keys(counts).map(function (id) { return { id: +id, days: counts[id] }; })
      .sort(function (a, b) { return b.days - a.days || a.id - b.id; }).slice(0, n || 5);
  }

  var api = { decodePanel: decodePanel, marketsFor: marketsFor, effect: effect, verdict: verdict, headline: headline,
              numberOnes: numberOnes, dayIndex: dayIndex, isoDay: isoDay };
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.WWEngine = api;
})(typeof window !== 'undefined' ? window : null);
