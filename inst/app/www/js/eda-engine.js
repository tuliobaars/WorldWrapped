/* WorldWrapped exploratory analysis engine: the browser twin of R/eda.R (ww_eda_validate(), ww_eda_daily(),
 * ww_eda_pair(), ww_eda_prep(), ww_eda_lagcor(), ww_eda_highlow(), ww_eda_markets()). The rules (limits,
 * signatures, refused patterns, date formats) come from R (ww_eda_rules(), shipped in the page), so
 * the two read files the same way; tests/testthat/test-eda.R runs both on the same files.
 * Uploaded data is only ever parsed as text and numbers: nothing in it is evaluated or inserted as markup.
 * Pure functions, no DOM; runs in Node for the tests. Host-safe (DLV-06): ASCII only. */
(function (root) {
  'use strict';

  function rows(df) {
    if (Array.isArray(df)) return df;
    var keys = Object.keys(df || {}), n = keys.length ? df[keys[0]].length : 0, out = [];
    for (var i = 0; i < n; i++) { var r = {}; keys.forEach(function (k) { r[k] = df[k][i]; }); out.push(r); }
    return out;
  }
  function nchar(s) { return s.length > 0 && /[\ud800-\udfff]/.test(s) ? Array.from(s).length : s.length; }
  function uniq(a) { var seen = new Set(), out = []; a.forEach(function (v) { if (!seen.has(v)) { seen.add(v); out.push(v); } }); return out; }
  function trim(s) { return String(s).replace(/^[ \t\r\n]+|[ \t\r\n]+$/g, ''); }
  function re(p, flags) { return new RegExp(p, flags || ''); }

  // ---------------------------------------------------------------- calendar (same arithmetic as R)
  function daysFromCivil(y, m, d) {
    y -= m <= 2 ? 1 : 0;
    var era = Math.floor((y >= 0 ? y : y - 399) / 400), yoe = y - era * 400;
    var doy = Math.floor((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1;
    var doe = yoe * 365 + Math.floor(yoe / 4) - Math.floor(yoe / 100) + doy;
    return era * 146097 + doe - 719468;
  }
  var isoMemo = new Map();
  function isoDay(days) {
    var s = isoMemo.get(days);
    if (s === undefined) { s = new Date(days * 86400000).toISOString().slice(0, 10); if (isoMemo.size < 50000) isoMemo.set(days, s); }
    return s;
  }
  function dayNumber(iso) { var p = String(iso).split('-'); return daysFromCivil(+p[0], +p[1], +p[2]); }
  function daysInMonth(y, m) { return m === 2 ? (((y % 4 === 0 && y % 100 !== 0) || y % 400 === 0) ? 29 : 28) : ([4, 6, 9, 11].indexOf(m) >= 0 ? 30 : 31); }

  // ---------------------------------------------------------------- parsing
  function split(lines, delim) {
    return lines.map(function (line) {
      if (line.indexOf('"') < 0) return line.split(delim);
      var fields = [], cur = '', j = 0, n = line.length, start = true;
      while (j < n) {
        var ch = line[j];
        if (start && ch === ' ' && delim !== ' ') { j++; continue; }
        if (start && ch === '"') {
          j++; var closed = false;
          while (j < n) {
            if (line[j] === '"') {
              if (j < n - 1 && line[j + 1] === '"') { cur += '"'; j += 2; continue; }
              closed = true; j++; break;
            }
            cur += line[j]; j++;
          }
          while (closed && j < n && line[j] === ' ') j++;
          if (!closed || (j < n && line[j] !== delim)) return null;
          start = false;
          continue;
        }
        if (ch === delim) { fields.push(cur); cur = ''; start = true; j++; continue; }
        if (ch === '"') return null;
        cur += ch; start = false; j++;
      }
      fields.push(cur);
      return fields;
    });
  }

  // parse each distinct value once (a year of daily rows per country repeats the same few hundred days)
  function parseTimes(x, dates, dayfirst) {
    var idx = new Map(), u = [], map = new Array(x.length);
    for (var i = 0; i < x.length; i++) { var k = idx.get(x[i]); if (k === undefined) { k = u.length; idx.set(x[i], k); u.push(x[i]); } map[i] = k; }
    var p = parseTimesU(u, dates, dayfirst);
    return { day: map.map(function (k) { return p.day[k]; }), format: map.map(function (k) { return p.format[k]; }),
             sub_daily: p.sub_daily, order: p.order, conflict: p.conflict, ambiguous: p.ambiguous };
  }
  function parseTimesU(x, dates, dayfirst) {
    var n = x.length, day = new Array(n).fill(NaN), fmt = new Array(n).fill(null), sub = false;
    var order = null, conflict = false, ambiguous = false;
    dates.forEach(function (f) {
      var rx = re(f.pattern), hit = [];
      for (var i = 0; i < n; i++) if (fmt[i] === null && rx.test(x[i])) { fmt[i] = f.id; hit.push(i); }
      if (!hit.length) return;
      if (f.id === 'epoch_s' || f.id === 'epoch_ms') {
        hit.forEach(function (i) { day[i] = Math.floor(Number(x[i]) / (f.id === 'epoch_ms' ? 1000 : 1) / 86400); });
        sub = true;
        return;
      }
      var m = hit.map(function (i) { return rx.exec(x[i]); });
      var part = function (r, k) { var v = r[k]; return v === undefined || v === '' ? NaN : Number(v); };
      var ys, mos, ds, mins = hit.map(function () { return 0; });
      if (f.id === 'dmy_or_mdy') {
        var a = m.map(function (r) { return part(r, 1); }), b = m.map(function (r) { return part(r, 2); });
        ys = m.map(function (r) { return part(r, 3); });
        var dmy = a.some(function (v) { return v > 12; }), mdy = b.some(function (v) { return v > 12; });
        conflict = dmy && mdy; ambiguous = !dmy && !mdy;
        order = dmy && !mdy ? 'dmy' : mdy && !dmy ? 'mdy' : dayfirst === false ? 'mdy' : 'dmy';
        ds = order === 'dmy' ? a : b; mos = order === 'dmy' ? b : a;
      } else {
        ys = m.map(function (r) { return part(r, 1); }); mos = m.map(function (r) { return part(r, 2); }); ds = m.map(function (r) { return part(r, 3); });
      }
      if (f.id === 'iso_time') {
        sub = true;
        mins = m.map(function (r) {
          var hh = part(r, 4), mi = part(r, 5), ss = part(r, 7); if (ss !== ss) ss = 0;
          var zone = r[9] || '', zz = zone.replace(/:/g, '');
          var off = (zone === '' || zone === 'Z') ? 0 : (zz[0] === '-' ? -1 : 1) * (Number(zz.slice(1, 3)) * 60 + Number(zz.slice(3, 5)));
          return (hh < 24 && mi < 60 && ss < 61) ? hh * 60 + mi - off : NaN;
        });
      }
      hit.forEach(function (i, k) {
        var y = ys[k], mo = mos[k], d = ds[k], mn = mins[k];
        var ok = mo >= 1 && mo <= 12 && d >= 1 && d <= daysInMonth(y, mo) && mn === mn;
        day[i] = ok ? daysFromCivil(y, mo, d) + Math.floor(mn / 1440) : NaN;
      });
    });
    return { day: day, format: fmt, sub_daily: sub, order: order, conflict: conflict, ambiguous: ambiguous };
  }

  function numbers(x, rules, comma) {
    var num = re(rules.number), numc = re(rules.number_comma);
    return x.map(function (v) {
      if (num.test(v)) return Number(v);
      if (comma && numc.test(v)) return Number(v.replace(',', '.'));
      return NaN;
    });
  }

  function places(x, rules, markets) {
    var codes = {}, names = {};
    markets.forEach(function (m) { codes[String(m.code).toUpperCase()] = m.code.toUpperCase(); names[String(m.name).toUpperCase()] = m.code; });
    return x.map(function (v) {
      var u = trim(v).toUpperCase();
      if (codes[u]) return codes[u];
      if (rules.all.indexOf(u) >= 0) return 'ALL';
      return names[u] || null;
    });
  }

  function hex(bytes, n) { var s = ''; for (var i = 0; i < Math.min(n, bytes.length); i++) s += (bytes[i] < 16 ? '0' : '') + bytes[i].toString(16); return s; }
  function utf8(bytes) {
    if (typeof TextDecoder !== 'undefined') { try { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); } catch (e) { return null; } }
    var s = Buffer.from(bytes).toString('utf8');
    return Buffer.from(s, 'utf8').equals(Buffer.from(bytes)) ? s : null;
  }
  function bytesOf(text) {
    if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(text);
    return new Uint8Array(Buffer.from(text, 'utf8'));
  }
  function fmt1(x) { return (Math.round(x * 10) / 10).toFixed(1); }

  // ---------------------------------------------------------------- JSON uploads (R: ww_eda_json_table())
  // A JSON file becomes the same table of text cells a CSV file gives; see R/eda.R for the rules.
  function jsonNum(x) {
    if (!isFinite(x)) return '';
    if (x === 0) return '0';
    return String(x);                      // integers in full below 1e21; others in their shortest exact form
  }
  function jsonStr(v) {
    if (typeof v === 'string') return v.replace(/[\t\r\n]/g, ' ');
    if (typeof v === 'boolean') return v ? '1' : '0';
    if (typeof v === 'number') return jsonNum(v);
    return '';
  }
  function isObj(v) { return v !== null && typeof v === 'object' && !Array.isArray(v); }
  function own(o, k) { return Object.prototype.hasOwnProperty.call(o, k); }
  function JsonFail(msg) { this.msg = msg; }
  function jsonFlatten(vals, prefix, env, reserved) {
    var n = vals.length, seen = new Map(), keys = [];
    for (var i = 0; i < n; i++) {
      var v = vals[i];
      if (!isObj(v)) continue;
      var ks = Object.keys(v);
      for (var q = 0; q < ks.length; q++) if (!seen.has(ks[q])) { seen.set(ks[q], true); keys.push(ks[q]); }
    }
    keys.forEach(function (k) {
      if (k === '') throw new JsonFail('Every field needs a name (the JSON has an empty key).');
      if (reserved.indexOf(k) >= 0) throw new JsonFail('Refused: the JSON uses the reserved key "' + k + '".');
      var sub = new Array(n), cls = new Array(n), hasS = false, hasNull = false, hasO = false, hasA = false;
      for (var i = 0; i < n; i++) {
        var v = vals[i], has = isObj(v) && own(v, k), x = has ? v[k] : undefined;
        sub[i] = x;
        if (x === undefined || x === null) { cls[i] = 0; if (has && x === null) hasNull = true; }
        else if (Array.isArray(x)) { cls[i] = 4; hasA = true; }
        else if (typeof x === 'object') { cls[i] = 3; hasO = true; }
        else { cls[i] = 2; hasS = true; }
      }
      var name = prefix + k;
      env.strings.push(k);
      if (hasS || (hasNull && !hasO && !hasA)) {
        var col = new Array(n);
        for (var j = 0; j < n; j++) { col[j] = cls[j] === 2 ? jsonStr(sub[j]) : ''; if (cls[j] === 2) env.strings.push(col[j]); }
        env.header.push(name); env.cols.push(col);
      }
      if (hasO) jsonFlatten(sub.map(function (x, j) { return cls[j] === 3 ? x : undefined; }), name + '.', env, reserved);
      if (hasA && env.lists.indexOf(name) < 0) env.lists.push(name);
    });
  }
  function jsonLabel(header, container) {
    var has = function () { for (var i = 0; i < arguments.length; i++) if (header.indexOf(arguments[i]) < 0) return false; return true; };
    if (has('ts', 'ms_played')) return 'Spotify extended streaming history';
    if (has('endTime', 'msPlayed')) return 'Spotify streaming history (account data)';
    var tr = header.some(function (h) { return h.indexOf('track.') === 0; });
    if (container === 'items' && header.indexOf('played_at') >= 0 && tr) return 'Spotify Web API: recently played';
    if (header.indexOf('added_at') >= 0 && tr) return 'Spotify Web API: saved or playlist tracks';
    return '';
  }
  function jsonTable(text, ext, L, J) {
    var fail = function (m) { return { ok: false, error: m }; }, invalid = 'The file is not valid JSON.';
    if (ext === 'jsonl' || ext === 'ndjson') {
      text = '[' + text.split(/\r\n|\n|\r/).filter(function (l) { return trim(l) !== ''; }).join(',') + ']';
    }
    if (/\\u00(0[0-8bBcCeEfF]|1[0-9a-fA-F])|\\u007[fF]/.test(text)) return fail('Refused: the JSON escapes control characters (like \\u0000), which text data never needs.');
    if (/\\u[dD][89a-fA-F]/.test(text)) {
      var t2 = text.replace(/\\u[dD][89abAB][0-9a-fA-F]{2}\\u[dD][c-fC-F][0-9a-fA-F]{2}/g, '');
      if (/\\u[dD][89a-fA-F][0-9a-fA-F]{2}/.test(t2)) return fail(invalid);
    }
    var bare = text.replace(/"[^"\\]*(?:\\.[^"\\]*)*"/g, '""');
    if (/[^ \t\r\n\[\]{}:,0-9eE+.\-truefalsn"]/.test(bare)) return fail(invalid);
    var first = trim(bare).charAt(0);
    if (first !== '[' && first !== '{') return fail(first ? 'The JSON must hold records: an array of objects, an object holding one, or columns.' : 'The file is empty.');
    var depth = 0, maxd = 0;
    for (var i = 0; i < bare.length; i++) {
      var c = bare.charCodeAt(i);
      if (c === 91 || c === 123) { depth++; if (depth > maxd) maxd = depth; } else if (c === 93 || c === 125) depth--;
    }
    if (maxd > L.json_depth) return fail('Refused: the JSON nests deeper than ' + L.json_depth + ' levels.');
    var x;
    try { x = JSON.parse(text); } catch (e) { return fail(invalid); }
    var reserved = [].concat(J.reserved), containers = [].concat(J.containers);
    var shape = 'array', container = null, recs = null, columnar = null, env = { header: [], cols: [], strings: [], lists: [] };
    if (isObj(x)) {
      var nm = Object.keys(x);
      var bad = nm.filter(function (k) { return reserved.indexOf(k) >= 0; });
      if (bad.length) return fail('Refused: the JSON uses the reserved key "' + bad[0] + '".');
      var lens = nm.map(function (k) { return Array.isArray(x[k]) ? x[k].length : -1; });
      var scalars = function (v) { return Array.isArray(v) && v.every(function (e) { return e === null || typeof e !== 'object'; }); };
      if (nm.length && lens.every(function (l) { return l >= 2 && l === lens[0]; }) && nm.every(function (k) { return scalars(x[k]); })) {
        shape = 'columns'; columnar = x;
      } else {
        var recList = function (v) { return Array.isArray(v) && v.length > 0 && v.every(isObj); };
        var cand = containers.filter(function (k) { return nm.indexOf(k) >= 0 && recList(x[k]); });
        if (!cand.length) { var arr = nm.filter(function (k) { return recList(x[k]); }); if (arr.length === 1) cand = arr; }
        if (!cand.length) return fail('The JSON must hold records: an array of objects, an object holding one (like "items"), or columns of equal length.');
        container = cand[0]; recs = x[container]; shape = 'object';
      }
    } else {
      recs = x;
      if (recs.length && !recs.every(isObj)) return fail('The JSON array must hold records (objects with named fields), not bare values or lists.');
    }
    var n;
    if (shape === 'columns') {
      n = columnar[Object.keys(columnar)[0]].length;
      var ks = Object.keys(columnar);
      for (var q = 0; q < ks.length; q++) {
        var k = ks[q];
        if (k === '') return fail('Every field needs a name (the JSON has an empty key).');
        var col = columnar[k].map(function (v) { return v === null ? '' : jsonStr(v); });
        env.header.push(k); env.cols.push(col); env.strings.push(k);
        columnar[k].forEach(function (v, j) { if (v !== null) env.strings.push(col[j]); });
      }
    } else {
      n = recs.length;
      if (n > L.rows) return fail('Too large: ' + n + ' records (limit ' + L.rows + ').');
      try { jsonFlatten(recs, '', env, reserved); } catch (e) { if (e instanceof JsonFail) return fail(e.msg); return fail(invalid); }
    }
    return { ok: true, header: env.header, cols: env.cols, n: n, shape: shape, container: container, lists: env.lists,
             label: jsonLabel(env.header, container), strings: env.strings };
  }

  // ---------------------------------------------------------------- the validator
  // input: Uint8Array (a file's bytes) or a string; opts: { first, last, today (ISO days), dayfirst, countries }
  function validate(input, name, rules, opts) {
    opts = opts || {};
    var L = rules.limits, checks = [];
    var add = function (id, level, group, label, detail) { checks.push({ id: id, level: level, group: group, label: label, detail: detail || '' }); };
    var done = function (ok, extra) { var o = { ok: !!ok, checks: checks }; if (extra) Object.keys(extra).forEach(function (k) { o[k] = extra[k]; }); return o; };
    var raw = typeof input === 'string' ? bytesOf(input) : input;
    var base = String(name || '').split(/[\\/]/).pop(), ext = base.indexOf('.') >= 0 ? base.replace(/^.*\./, '').toLowerCase() : '';
    var exts = [].concat(rules.extensions), J = rules.json;
    if (base.indexOf('.') < 0 || exts.indexOf(ext) < 0) {
      add('file-type', 'fail', 'security', 'File type', 'Only .csv, .tsv, .txt and .json files are accepted (this one is .' + ext + ').');
      return done(false);
    }
    var isJson = [].concat(J.extensions).indexOf(ext) >= 0;
    add('file-type', 'pass', 'security', 'File type', '.' + ext + (isJson ? ' data file' : ' text file'));
    var maxBytes = isJson ? L.json_bytes : L.bytes;
    if (raw.length > maxBytes) { add('size', 'fail', 'security', 'Size', 'The file is ' + fmt1(raw.length / 1e6) + ' MB; the limit is ' + Math.round(maxBytes / 1e6) + ' MB.'); return done(false); }
    var body = raw;
    if (body.length >= 3 && body[0] === 239 && body[1] === 187 && body[2] === 191) body = body.subarray(3);
    var head = hex(body, 8), sig = rows(rules.signatures).filter(function (s) { return head.indexOf(s.hex) === 0; });
    if (sig.length) { add('signature', 'fail', 'security', 'File signature', 'This is ' + sig[0].what + ', not a text data file.'); return done(false); }
    add('signature', 'pass', 'security', 'File signature', 'Plain text');
    for (var i = 0; i < body.length; i++) {
      var c = body[i];
      if (c === 0 || c === 127 || (c < 32 && c !== 9 && c !== 10 && c !== 13)) {
        add('binary', 'fail', 'security', 'Binary content', 'The file contains control characters: it is not plain text.');
        return done(false);
      }
    }
    add('binary', 'pass', 'security', 'Binary content', 'None');
    var text = utf8(body);
    if (text === null) { add('encoding', 'fail', 'security', 'Encoding', 'The file is not valid UTF-8. Save it as UTF-8 (CSV UTF-8) and try again.'); return done(false); }
    add('encoding', 'pass', 'security', 'Encoding', 'UTF-8');
    var pats = rows(rules.patterns);
    var codeChecks = function (txt) {
      for (var k = 0; k < pats.length; k++) {
        if (re(pats[k].pattern, 'i').test(txt)) {
          add(pats[k].id, 'fail', 'security', pats[k].id === 'markup' ? 'Markup' : 'Code', 'Refused: the file contains ' + pats[k].what + '. Data files cannot carry code.');
          return false;
        }
      }
      add('markup', 'pass', 'security', 'Markup', 'None');
      add('code', 'pass', 'security', 'Code', 'None');
      return true;
    };
    var blob = re('^[A-Za-z0-9+/=_-]{' + L.payload + ',}$');
    var payloadCheck = function (cells) {
      for (var q = 0; q < cells.length; q++) if (blob.test(cells[q])) { add('payload', 'fail', 'security', 'Encoded content', 'Refused: a cell holds a long encoded blob, which is how files hide code.'); return false; }
      add('payload', 'pass', 'security', 'Encoded content', 'None');
      return true;
    };
    var longCell = function (c) { return c.length > L.cell && nchar(c) > L.cell; };
    var header, nc, data, delim, jt = null;
    if (isJson) {
      // JSON: parsed into the same table of text cells (jsonTable())
      jt = jsonTable(text, ext, L, J);
      if (!jt.ok) { add('json', 'fail', 'security', 'JSON', jt.error); return done(false); }
      add('json', 'pass', 'security', 'JSON', 'Valid JSON: ' + jt.n + ' record' + (jt.n === 1 ? '' : 's') +
        (jt.shape === 'columns' ? ' (as columns)' : jt.shape === 'object' ? ' in "' + jt.container + '"' : '') + (jt.label ? ' \u00b7 ' + jt.label : ''));
      if (!codeChecks(jt.strings.join('\n'))) return done(false);
      header = jt.header; nc = header.length;
      var jcells = header.slice();
      jt.cols.forEach(function (col) { for (var q = 0; q < col.length; q++) jcells.push(col[q]); });
      if (jcells.some(longCell)) { add('size', 'fail', 'security', 'Size', 'A cell is longer than ' + L.cell + ' characters.'); return done(false); }
      add('size', 'pass', 'security', 'Size', jt.n + ' records, ' + Math.round(raw.length / 1000) + ' kB');
      if (!payloadCheck(jcells)) return done(false);
      add('formula', 'pass', 'security', 'Spreadsheet formulas', 'Not applicable: JSON is not opened by spreadsheets, and only numbers are kept');
      if (nc > L.json_cols) { add('structure', 'fail', 'format', 'Structure', nc + ' fields; the limit is ' + L.json_cols + '.'); return done(false); }
      var lowj = header.map(function (h) { return h.toLowerCase(); });
      if (!nc || lowj.some(function (h, i) { return lowj.indexOf(h) !== i; })) {
        add('structure', 'fail', 'format', 'Structure', !nc ? 'The records have no fields.' : 'Field names must be unique (ignoring case).'); return done(false);
      }
      if (jt.n < L.min_rows) { add('structure', 'fail', 'format', 'Structure', 'The file needs at least two records.'); return done(false); }
      add('structure', 'pass', 'format', 'Structure', jt.n + ' records, ' + nc + ' field' + (nc === 1 ? '' : 's') +
        (jt.lists.length ? '; lists left out: ' + jt.lists.slice(0, 4).join(', ') : ''));
      data = new Array(jt.n);
      for (var r = 0; r < jt.n; r++) { var row = new Array(nc); for (var q2 = 0; q2 < nc; q2++) row[q2] = jt.cols[q2][r]; data[r] = row; }
      delim = ',';
    } else {
      var lines = text.split(/\r\n|\n|\r/);
      while (lines.length && !trim(lines[lines.length - 1])) lines.pop();
      var too = [];
      if (lines.length - 1 > L.rows) too.push((lines.length - 1) + ' rows (limit ' + L.rows + ')');
      if (lines.some(function (l) { return l.length > L.line && nchar(l) > L.line; })) too.push('a line longer than ' + L.line + ' characters');
      if (too.length) { add('size', 'fail', 'security', 'Size', 'Too large: ' + too.join(', ') + '.'); return done(false); }
      if (!codeChecks(text)) return done(false);

      // structure, and the cell-level security checks
      if (!lines.length) { add('structure', 'fail', 'format', 'Structure', 'The file is empty.'); return done(false); }
      var strip = lines[0].replace(/"([^"]|"")*"/g, '');
      var counts = [[',', (strip.match(/,/g) || []).length], [';', (strip.match(/;/g) || []).length], ['\t', (strip.match(/\t/g) || []).length]];
      delim = counts.reduce(function (b, c) { return c[1] > b[1] ? c : b; })[0];
      var fields = split(lines, delim);
      var badq = []; fields.forEach(function (f, i) { if (f === null) badq.push(i + 1); });
      if (badq.length) { add('structure', 'fail', 'format', 'Structure', 'Unbalanced quotes on line' + (badq.length > 1 ? 's ' : ' ') + badq.slice(0, 3).join(', ') + '.'); return done(false); }
      fields = fields.map(function (f) { return f.map(trim); });
      var cells = []; fields.forEach(function (f) { for (var q2 = 0; q2 < f.length; q2++) cells.push(f[q2]); });
      if (cells.some(longCell)) { add('size', 'fail', 'security', 'Size', 'A cell is longer than ' + L.cell + ' characters.'); return done(false); }
      add('size', 'pass', 'security', 'Size', lines.length + ' lines, ' + Math.round(raw.length / 1000) + ' kB');
      if (!payloadCheck(cells)) return done(false);
      var num0 = re(rules.number), numc0 = re(rules.number_comma), missing0 = [].concat(rules.missing);
      var nform = cells.filter(function (c) { return /^[=@]/.test(c) || (/^[+-]/.test(c) && !num0.test(c) && !numc0.test(c) && missing0.indexOf(c.toLowerCase()) < 0); }).length;
      if (nform) { add('formula', 'fail', 'security', 'Spreadsheet formulas', 'Refused: ' + nform + ' cell' + (nform > 1 ? 's start' : ' starts') + ' like a spreadsheet formula (=, +, -, @), which spreadsheets would run.'); return done(false); }
      add('formula', 'pass', 'security', 'Spreadsheet formulas', 'None');

      header = fields[0]; nc = header.length;
      if (nc > L.cols) { add('structure', 'fail', 'format', 'Structure', nc + ' columns; the limit is ' + L.cols + '.'); return done(false); }
      var lowh = header.map(function (h) { return h.toLowerCase(); });
      if (header.some(function (h) { return !h; }) || lowh.some(function (h, i) { return lowh.indexOf(h) !== i; })) {
        add('structure', 'fail', 'format', 'Structure', 'Every column needs a name, and names must be unique.'); return done(false);
      }
      data = fields.slice(1);
      if (data.length < L.min_rows) { add('structure', 'fail', 'format', 'Structure', 'The file needs a header and at least two rows of data.'); return done(false); }
      var ragged = []; data.forEach(function (r, i) { if (r.length !== nc) ragged.push(i + 2); });
      if (ragged.length) {
        var nr = ragged.length;
        add('structure', 'fail', 'format', 'Structure', nr + ' row' + (nr > 1 ? 's do' : ' does') + ' not have ' + nc + ' cells (line' + (nr > 1 ? 's ' : ' ') + ragged.slice(0, 3).join(', ') + ').');
        return done(false);
      }
      add('structure', 'pass', 'format', 'Structure', data.length + ' rows, ' + nc + ' columns, separated by ' + ({ ',': 'commas', ';': 'semicolons', '\t': 'tabs' })[delim]);
    }

    // personal data: left out before anything reads it
    var pers = re(rules.personal, 'i'), keepCol = header.map(function (h) { return !pers.test(h.replace(/^.*[.]/, '')); });
    if (keepCol.indexOf(false) >= 0) {
      add('personal', 'warn', 'format', 'Personal data', 'Left out, never analysed or kept: ' + header.filter(function (h, j) { return !keepCol[j]; }).join(', '));
      header = header.filter(function (h, j) { return keepCol[j]; });
      data = data.map(function (r) { return r.filter(function (v, j) { return keepCol[j]; }); });
      nc = header.length;
      if (!nc) { add('time', 'fail', 'format', 'Time column', 'No column of dates or times was found.'); return done(false); }
    } else add('personal', 'pass', 'format', 'Personal data', 'None found');
    var num = re(rules.number), missing = [].concat(rules.missing);
    var col = function (j) { return data.map(function (r) { return r[j]; }); };
    var isMiss = function (v) { return missing.indexOf(v.toLowerCase()) >= 0; };

    // the time column
    var tre = re(rules.time_names, 'i'), byName = [];
    header.forEach(function (h, j) { if (tre.test(h)) byName.push(j); });
    var cand = byName.length ? [byName[0]] : header.map(function (h, j) { return j; });
    var tcol = -1, tp = null, tkeep = null;
    for (var ci = 0; ci < cand.length; ci++) {
      var j = cand[ci], v = col(j), keep = v.map(function (x) { return !isMiss(x); }), vk = v.filter(function (x, i) { return keep[i]; });
      var p = parseTimes(vk, rows(rules.dates), opts.dayfirst);
      var share = vk.length ? p.day.filter(function (d) { return d === d; }).length / vk.length : 0;
      if (share >= L.parse_share && vk.length >= 2) { tcol = j; tp = p; tkeep = keep; break; }
      if (byName.length) {
        add('time', 'fail', 'format', 'Time column', 'Column "' + header[j] + '" has ' + Math.round(100 * (1 - share)) + '% unreadable dates. Use dates like 2024-05-17 or 2024-05-17T14:30Z.');
        return done(false);
      }
    }
    if (tcol < 0) { add('time', 'fail', 'format', 'Time column', 'No column of dates or times was found.'); return done(false); }
    var fm = tp.format.filter(function (f, i, a) { return f !== null && a.indexOf(f) === i; });
    if (fm.filter(function (f) { return f !== 'iso' && f !== 'iso_time'; }).length && fm.length > 1) {
      add('time', 'fail', 'format', 'Time column', 'Column "' + header[tcol] + '" mixes date formats; use one.'); return done(false);
    }
    if (tp.conflict) { add('time', 'fail', 'format', 'Time column', 'Some dates read day first and others month first.'); return done(false); }
    var day = new Array(data.length).fill(NaN), q = 0;
    tkeep.forEach(function (k, i) { if (k) day[i] = tp.day[q++]; });
    var nbad = day.filter(function (d) { return d !== d; }).length;
    add('time', tp.ambiguous || nbad ? 'warn' : 'pass', 'format', 'Time column',
      '"' + header[tcol] + '"' + (tp.sub_daily ? ', with times (combined per UTC day)' : ', daily dates') +
      (fm.length === 1 && fm[0] === 'dmy_or_mdy' ? (tp.order === 'dmy' ? ', day first' : ', month first') : '') +
      (nbad ? '; ' + nbad + ' row' + (nbad > 1 ? 's' : '') + ' without a readable date dropped' : '') +
      (tp.ambiguous ? '. Dates like 03/04/2024 could be day or month first: read as the option says.' : ''));

    // the place column
    var pre = re(rules.place_names, 'i'), pcol = -1;
    header.forEach(function (h, j) { if (pcol < 0 && j !== tcol && pre.test(h)) pcol = j; });
    var place = data.map(function () { return 'ALL'; });
    if (pcol >= 0) {
      var raw_p = col(pcol);
      place = places(raw_p, rules, opts.markets || []);
      var unknown = uniq(raw_p.filter(function (v, i) { return place[i] === null; }));
      var nun = place.filter(function (p) { return p === null; }).length, shu = nun / place.length;
      if (shu > L.unknown_fail) {
        add('places', 'fail', 'consistency', 'Places', Math.round(100 * shu) + '% of the places in "' + header[pcol] + '" are not countries with a chart. Use ISO codes (BR, US...) or country names.');
        return done(false);
      }
      var nm = uniq(place.filter(function (p) { return p !== null && p !== 'ALL'; })).length;
      add('places', unknown.length ? 'warn' : 'pass', 'consistency', 'Places',
        '"' + header[pcol] + '": ' + nm + (nm === 1 ? ' country' : ' countries') + (place.indexOf('ALL') >= 0 ? ' and worldwide rows' : '') +
        (unknown.length ? '; ' + nun + ' row' + (nun > 1 ? 's' : '') + ' with unknown places dropped (' + unknown.slice(0, 5).join(', ') + ')' : ''));
    } else add('places', 'pass', 'consistency', 'Places', 'No place column: the data is read as worldwide');

    // the values
    var comma = delim === ';' || delim === '\t', values = Object.create(null), vnames = [], ignored = [], bad = 0;
    header.forEach(function (h, j) {
      if (j === tcol || j === pcol) return;
      var v = col(j), keep = v.map(function (x) { return !isMiss(x); });
      if (!keep.some(Boolean)) { ignored.push(h); return; }
      var nv = numbers(v, rules, comma), nk = 0, ok = 0;
      keep.forEach(function (k, i) { if (k) { nk++; if (nv[i] === nv[i]) ok++; } });
      if (ok / nk >= L.numeric_share) { bad += nk - ok; values[h] = nv; vnames.push(h); } else ignored.push(h);
    });
    if (!vnames.length) { add('values', 'fail', 'format', 'Values', 'No column of numbers was found.'); return done(false); }
    // Spotify's milliseconds of listening, also as minutes
    var msr = re(rules.ms_played, 'i'), ms = vnames.filter(function (h) { return msr.test(h); });
    var added = ms.length > 0 && header.map(function (h) { return h.toLowerCase(); }).indexOf('minutes_played') < 0;
    if (added) { values.minutes_played = values[ms[0]].map(function (x) { return x / 60000; }); vnames.push('minutes_played'); }
    var listSome = function (x) { return x.slice(0, 8).join(', ') + (x.length > 8 ? ' and ' + (x.length - 8) + ' more' : ''); };
    add('values', bad || ignored.length ? 'warn' : 'pass', 'format', 'Values',
      vnames.length + ' numeric column' + (vnames.length > 1 ? 's' : '') + ' (' + listSome(vnames) + ')' +
      (added ? '; minutes_played added (' + ms[0] + ' / 60,000)' : '') +
      (bad ? '; ' + bad + ' cell' + (bad > 1 ? 's' : '') + ' that are not numbers read as missing' : '') +
      (ignored.length ? '; text column' + (ignored.length > 1 ? 's' : '') + ' ignored: ' + listSome(ignored) : ''));

    // consistency
    var keepRow = day.map(function (d, i) { return d === d && place[i] !== null; });
    var dayK = [], plK = [], vals = Object.create(null);
    vnames.forEach(function (h) { vals[h] = []; });
    keepRow.forEach(function (k, i) { if (!k) return; dayK.push(day[i]); plK.push(place[i]); vnames.forEach(function (h) { vals[h].push(values[h][i]); }); });
    var seen = Object.create(null), dup = 0;
    dayK.forEach(function (d, i) { var key = d + ' ' + plK[i]; if (seen[key]) dup++; else seen[key] = true; });
    add('duplicates', dup && !tp.sub_daily ? 'warn' : 'pass', 'consistency', 'Repeated days',
      !dup ? 'Each day and place appears once' : tp.sub_daily ? dup + ' extra timestamps on days already seen: combined per day' :
      dup + ' day-and-place pair' + (dup > 1 ? 's repeat' : ' repeats') + ': combined with the aggregation you pick');
    var f = dayNumber(opts.first), l = dayNumber(opts.last);
    var ud = uniq(dayK);
    var inside = ud.filter(function (d) { return d >= f && d <= l; }).length;
    if (!inside) { add('coverage', 'fail', 'consistency', 'Overlap with the charts', 'No date falls inside the charts\u2019 period (' + opts.first + ' to ' + opts.last + ').'); return done(false); }
    add('coverage', inside / ud.length < 0.5 ? 'warn' : 'pass', 'consistency', 'Overlap with the charts',
      inside + ' of ' + ud.length + ' days fall inside the charts\u2019 period (' + opts.first + ' to ' + opts.last + ')');
    var today = dayNumber(opts.today), fut = ud.filter(function (d) { return d > today; }).length;
    add('future', fut ? 'warn' : 'pass', 'consistency', 'Future dates', fut ? fut + ' day' + (fut > 1 ? 's are' : ' is') + ' after today' : 'None');
    var miss = vnames.reduce(function (s, h) { return s + vals[h].filter(function (v) { return v !== v; }).length / vals[h].length; }, 0) / vnames.length;
    add('missing', miss > L.missing_warn ? 'warn' : 'pass', 'consistency', 'Missing values', Math.round(100 * miss) + '% of the numeric cells are empty');
    var cons = vnames.filter(function (h) {            // fewer than two distinct values?
      var first = NaN, arr = vals[h];
      for (var i = 0; i < arr.length; i++) { var v = arr[i]; if (v === v) { if (first !== first) first = v; else if (v !== first) return false; } }
      return true;
    });
    add('constant', cons.length ? 'warn' : 'pass', 'consistency', 'Variation', cons.length ? 'No variation in: ' + cons.join(', ') : 'Every numeric column varies');
    var dmin = Infinity, dmax = -Infinity; dayK.forEach(function (d) { if (d < dmin) dmin = d; if (d > dmax) dmax = d; });
    var mk = uniq(plK.filter(function (p) { return p !== 'ALL'; })).sort();
    return done(true, {
      columns: { time: header[tcol], place: pcol >= 0 ? header[pcol] : null, numeric: vnames, ignored: ignored },
      data: { day: dayK.map(isoDay), place: plK, values: vals },
      summary: { rows: dayK.length, first: isoDay(dmin), last: isoDay(dmax), days: ud.length, inside: inside, markets: mk, sub_daily: tp.sub_daily,
                 format: jt ? jt.label : '' }
    });
  }

  // ---------------------------------------------------------------- daily series and analyses
  // panel: WWEngine.decodePanel() output (start in ms, days, codes, values)
  function daily(data, column, fn, panel) {
    var start = Math.round(panel.start / 86400000), nd = panel.days, out = {}, acc = {};
    var v = data.values[column];
    data.day.forEach(function (iso, i) {
      var d = dayNumber(iso) - start + 1, x = v[i];
      if (d < 1 || d > nd || !(x === x) || x === null) return;
      var pl = data.place[i], a = acc[pl] || (acc[pl] = {});
      var c = a[d] || (a[d] = { s: 0, n: 0, mx: -Infinity, mn: Infinity });
      c.s += x; c.n++; if (x > c.mx) c.mx = x; if (x < c.mn) c.mn = x;
    });
    Object.keys(acc).sort().forEach(function (pl) {
      var s = new Float64Array(nd).fill(NaN);
      Object.keys(acc[pl]).forEach(function (d) {
        var c = acc[pl][d];
        s[d - 1] = fn === 'sum' ? c.s : fn === 'max' ? c.mx : fn === 'min' ? c.mn : fn === 'count' ? c.n : c.s / c.n;
      });
      out[pl] = s;
    });
    return out;
  }

  function gmeanCols(panel, metric, codes) {
    var X = panel.values[metric], nd = panel.days, out = new Float64Array(nd);
    var idx = codes.map(function (c) { return panel.codes.indexOf(c); });
    for (var t = 0; t < nd; t++) {
      var s = 0, n = 0;
      idx.forEach(function (m) { var v = X[m * nd + t]; if (v === v) { s += v; n++; } });
      out[t] = n ? s / n : NaN;
    }
    return out;
  }

  function pair(dly, panel, metric, markets) {
    var own = markets.filter(function (m) { return m !== 'ALL' && dly[m]; });
    var nd = panel.days;
    if (own.length) {
      var x = new Float64Array(nd);
      for (var t = 0; t < nd; t++) {
        var s = 0, n = 0;
        own.forEach(function (m) { var v = dly[m][t]; if (v === v) { s += v; n++; } });
        x[t] = n ? s / n : NaN;
      }
      return { x: x, y: gmeanCols(panel, metric, own), markets: own, matched: true };
    }
    if (!dly.ALL) throw new Error('the data has no values for these countries');
    return { x: dly.ALL, y: gmeanCols(panel, metric, markets), markets: markets, matched: false };
  }

  // a, b: 1-based window; smooth: 0 or 7; transform: level | change | weekly
  function prep(s, a, b, smooth, transform) {
    var nd = s.length, out = new Float64Array(nd).fill(NaN), w = new Float64Array(nd).fill(NaN), t;
    for (t = a; t <= b; t++) w[t - 1] = s[t - 1];
    if (smooth > 1) {
      var sm = new Float64Array(nd).fill(NaN), need = Math.ceil(smooth / 2);
      for (t = a; t <= b; t++) {
        var sum = 0, n = 0;
        for (var u = Math.max(a, t - smooth + 1); u <= t; u++) { var v = w[u - 1]; if (v === v) { sum += v; n++; } }
        if (n >= need) sm[t - 1] = sum / n;
      }
      w = sm;
    }
    if (transform === 'change') { for (t = a + 1; t <= b; t++) out[t - 1] = w[t - 1] - w[t - 2]; }
    else if (transform === 'weekly') {
      for (var k = 0; k < 7; k++) {
        var ss = 0, nn = 0, ii = [];
        for (t = a; t <= b; t++) if ((t - 1) % 7 === k) { ii.push(t); var vv = w[t - 1]; if (vv === vv) { ss += vv; nn++; } }
        var mu = nn ? ss / nn : NaN;
        ii.forEach(function (t2) { out[t2 - 1] = w[t2 - 1] - mu; });
      }
    } else { for (t = a; t <= b; t++) out[t - 1] = w[t - 1]; }
    return out;
  }

  function cor(x, y) {
    var xs = [], ys = [];
    for (var i = 0; i < x.length; i++) { var a = x[i], b = y[i]; if (a === a && b === b) { xs.push(a); ys.push(b); } }
    var n = xs.length;
    if (n < 10) return { r: NaN, n: n };
    var mx = 0, my = 0; xs.forEach(function (v) { mx += v; }); ys.forEach(function (v) { my += v; }); mx /= n; my /= n;
    var sxy = 0, sxx = 0, syy = 0;
    for (i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) * (xs[i] - mx); syy += (ys[i] - my) * (ys[i] - my); }
    return { r: sxx > 0 && syy > 0 ? sxy / Math.sqrt(sxx * syy) : NaN, n: n };
  }

  function rank(v) {
    var o = v.map(function (x, i) { return i; }).sort(function (i, j) { return v[i] - v[j] || i - j; });
    var r = new Array(v.length), i = 0;
    while (i < o.length) {
      var j = i;
      while (j < o.length - 1 && v[o[j + 1]] === v[o[i]]) j++;
      for (var k = i; k <= j; k++) r[o[k]] = (i + j) / 2 + 1;
      i = j + 1;
    }
    return r;
  }

  function shiftsFor(len, step) { var s = []; for (var k = step; k <= len - step; k += step) s.push(k); return s; }

  function lagcor(x, y, a, b, maxlag, step) {
    step = step || 7; maxlag = maxlag || 0;
    var len = b - a + 1, nd = x.length, lags = [];
    for (var k = -maxlag; k <= maxlag; k++) lags.push(k);
    var atLag = function (xx, k) {
      var yy = new Float64Array(nd).fill(NaN);
      for (var t = a; t <= b; t++) { var src = t + k; if (src >= a && src <= b) yy[t - 1] = y[src - 1]; }
      return cor(xx, yy);
    };
    var scan = function (xx) { return lags.map(function (k) { return atLag(xx, k).r; }); };
    var rs = scan(x);
    if (rs.every(function (r) { return !(r === r); })) throw new Error('fewer than 10 days with both series: widen the window or pick other countries');
    var best = 0, bv = -Infinity;
    rs.forEach(function (r, i) { var v = r === r ? Math.abs(r) : -Infinity; if (v > bv) { bv = v; best = i; } });
    var obs = Math.abs(rs[best]);
    var mx = shiftsFor(len, step).map(function (sft) {
      var xs = Float64Array.from(x);
      for (var i = 0; i < len; i++) xs[a - 1 + i] = x[a - 1 + ((i + sft) % len)];
      var r = scan(xs).filter(function (v) { return v === v; });
      return r.length ? Math.max.apply(null, r.map(Math.abs)) : NaN;
    }).filter(function (v) { return v === v; });
    var lag = lags[best], yb = new Float64Array(nd).fill(NaN);
    for (var t = a; t <= b; t++) { var src = t + lag; if (src >= a && src <= b) yb[t - 1] = y[src - 1]; }
    var xs2 = [], ys2 = [];
    for (t = 0; t < nd; t++) if (x[t] === x[t] && yb[t] === yb[t]) { xs2.push(x[t]); ys2.push(yb[t]); }
    var rho = xs2.length >= 10 ? cor(rank(xs2), rank(ys2)).r : NaN;
    var mxs = xs2.reduce(function (s, v) { return s + v; }, 0) / xs2.length, mys = ys2.reduce(function (s, v) { return s + v; }, 0) / ys2.length, sxx = 0, sxy = 0;
    xs2.forEach(function (v, i) { sxx += (v - mxs) * (v - mxs); sxy += (v - mxs) * (ys2[i] - mys); });
    var ge = mx.filter(function (v) { return v >= obs; }).length;
    return { lags: lags, r: rs, lag: lag, r_best: rs[best], n: xs2.length, spearman: rho, slope: sxx > 0 ? sxy / sxx : NaN,
             p: (1 + ge) / (1 + mx.length), n_shifts: mx.length };
  }

  function highlow(x, ys, a, b, q, step) {
    step = step || 7;
    var len = b - a + 1, xv = Array.prototype.slice.call(x, a - 1, b), keys = Object.keys(ys);
    var vals = xv.filter(function (v) { return v === v; }).sort(function (p, r) { return p - r; });
    if (vals.length < 10) throw new Error('fewer than 10 days of your data in the window');
    var thr = vals[Math.floor(vals.length * (1 - q))];
    var diffFor = function (xw) {
      return keys.map(function (k) {
        var y = ys[k], hs = 0, hn = 0, ls = 0, ln = 0;
        for (var i = 0; i < len; i++) {
          var xx = xw[i], yy = y[a - 1 + i];
          if (!(xx === xx) || !(yy === yy)) continue;
          if (xx >= thr) { hs += yy; hn++; } else { ls += yy; ln++; }
        }
        return hn < 2 || ln < 2 ? NaN : hs / hn - ls / ln;
      });
    };
    var obs = diffFor(xv);
    var P = shiftsFor(len, step).map(function (sft) {
      var xs = new Array(len); for (var i = 0; i < len; i++) xs[i] = xv[(i + sft) % len];
      return diffFor(xs);
    });
    var sd = keys.map(function (k, j) {
      var r = P.map(function (row) { return row[j]; }).filter(function (v) { return v === v; }), n = r.length;
      if (n <= 2) return NaN;
      var m = r.reduce(function (s, v) { return s + v; }, 0) / n;
      return Math.sqrt(r.reduce(function (s, v) { return s + (v - m) * (v - m); }, 0) / (n - 1));
    });
    var z = obs.map(function (d, j) { return d / sd[j]; });
    var p = obs.map(function (d, j) {
      var r = P.map(function (row) { return row[j]; }).filter(function (v) { return v === v; });
      return !(d === d) || !r.length ? NaN : (1 + r.filter(function (v) { return Math.abs(v) >= Math.abs(d); }).length) / (1 + r.length);
    });
    var zmax = P.map(function (row) {
      var best = NaN;
      row.forEach(function (v, j) { var w = Math.abs(v / sd[j]); if (w === w && !(best >= w)) best = w; });
      return best;
    }).filter(function (v) { return v === v; });
    var mz = NaN; z.forEach(function (v) { var w = Math.abs(v); if (w === w && !(mz >= w)) mz = w; });
    var obj = function (arr) { var o = {}; keys.forEach(function (k, j) { o[k] = arr[j]; }); return o; };
    return { threshold: thr, high_days: xv.filter(function (v) { return v === v && v >= thr; }).length,
             other_days: xv.filter(function (v) { return v === v && v < thr; }).length,
             diff: obj(obs), z: obj(z), p: obj(p),
             p_family: mz === mz ? (1 + zmax.filter(function (v) { return v >= mz; }).length) / (1 + zmax.length) : NaN, n_shifts: zmax.length };
  }

  // Student t (two-sided p) through the regularised incomplete beta function
  function lgamma(x) {
    var c = [76.18009172947146, -86.50532032941677, 24.01409824083091, -1.231739572450155, 0.1208650973866179e-2, -0.5395239384953e-5];
    var y = x, tmp = x + 5.5; tmp -= (x + 0.5) * Math.log(tmp);
    var ser = 1.000000000190015; for (var j = 0; j < 6; j++) ser += c[j] / ++y;
    return -tmp + Math.log(2.5066282746310005 * ser / x);
  }
  function betacf(a, b, x) {
    var MAXIT = 300, EPS = 3e-16, FPMIN = 1e-300, qab = a + b, qap = a + 1, qam = a - 1, c = 1, d = 1 - qab * x / qap;
    if (Math.abs(d) < FPMIN) d = FPMIN; d = 1 / d; var h = d;
    for (var m = 1; m <= MAXIT; m++) {
      var m2 = 2 * m, aa = m * (b - m) * x / ((qam + m2) * (a + m2));
      d = 1 + aa * d; if (Math.abs(d) < FPMIN) d = FPMIN; c = 1 + aa / c; if (Math.abs(c) < FPMIN) c = FPMIN; d = 1 / d; h *= d * c;
      aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2));
      d = 1 + aa * d; if (Math.abs(d) < FPMIN) d = FPMIN; c = 1 + aa / c; if (Math.abs(c) < FPMIN) c = FPMIN; d = 1 / d;
      var del = d * c; h *= del; if (Math.abs(del - 1) < EPS) break;
    }
    return h;
  }
  function ibeta(x, a, b) {
    if (x <= 0) return 0; if (x >= 1) return 1;
    var bt = Math.exp(lgamma(a + b) - lgamma(a) - lgamma(b) + a * Math.log(x) + b * Math.log(1 - x));
    return x < (a + 1) / (a + b + 2) ? bt * betacf(a, b, x) / a : 1 - bt * betacf(b, a, 1 - x) / b;
  }
  function tTwoSided(t, df) { return ibeta(df / (df + t * t), df / 2, 0.5); }

  function markets(dly, panel, metric, a, b, codes) {
    var X = panel.values[metric], nd = panel.days;
    var meanW = function (get) { var s = 0, n = 0; for (var t = a; t <= b; t++) { var v = get(t - 1); if (v === v) { s += v; n++; } } return n ? s / n : NaN; };
    var pts = codes.filter(function (m) { return m !== 'ALL' && dly[m]; }).map(function (m) {
      var ci = panel.codes.indexOf(m);
      return { code: m, x: meanW(function (t) { return dly[m][t]; }), y: ci < 0 ? NaN : meanW(function (t) { return X[ci * nd + t]; }) };
    }).filter(function (p) { return p.x === p.x && p.y === p.y; });
    var n = pts.length;
    if (n < 5) throw new Error('this needs data for at least 5 countries');
    var pear = function (xs, ys) {
      var mx = xs.reduce(function (s, v) { return s + v; }, 0) / n, my = ys.reduce(function (s, v) { return s + v; }, 0) / n, sxy = 0, sxx = 0, syy = 0;
      for (var i = 0; i < n; i++) { sxy += (xs[i] - mx) * (ys[i] - my); sxx += (xs[i] - mx) * (xs[i] - mx); syy += (ys[i] - my) * (ys[i] - my); }
      return { r: sxx > 0 && syy > 0 ? sxy / Math.sqrt(sxx * syy) : NaN, slope: sxx > 0 ? sxy / sxx : NaN, mx: mx, my: my };
    };
    var xs = pts.map(function (p) { return p.x; }), ys = pts.map(function (p) { return p.y; });
    var P = pear(xs, ys), S = pear(rank(xs), rank(ys));
    // a perfect correlation (|r| = 1, which rounding can also produce) has p = 0, as in cor.test()
    var tp = function (r) { return !(r === r) ? NaN : Math.abs(r) >= 1 ? 0 : tTwoSided(Math.abs(r * Math.sqrt((n - 2) / (1 - r * r))), n - 2); };
    return { points: pts, n: n, r: P.r, p: tp(P.r), spearman: S.r, p_spearman: tp(S.r), slope: P.slope, intercept: P.my - P.slope * P.mx };
  }

  var api = { validate: validate, jsonTable: jsonTable, daily: daily, pair: pair, prep: prep, cor: cor, rank: rank, lagcor: lagcor, highlow: highlow,
              markets: markets, tTwoSided: tTwoSided, isoDay: isoDay, dayNumber: dayNumber, parseTimes: parseTimes, split: split };
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.WWEda = api;
})(typeof window !== 'undefined' ? window : null);
