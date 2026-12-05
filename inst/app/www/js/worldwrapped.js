/* WorldWrapped front end (taiga Lumen). One script for both hosts:
 *   data-mode="html"  -> LocalTransport: every country and song record is embedded in the page.
 *   data-mode="shiny" -> ShinyTransport: countries, song records and search come from the server over
 *                        one input (ww_msg) and one custom message (ww-msg) (taiga DLV-11).
 * No dependencies, no network. Host-safe (DLV-06): ASCII only, no literal markup tags for hosts to
 * re-parse (non-ASCII text is written as \u escapes). */
(function () {
  'use strict';
  if (typeof document === 'undefined') return;

  var REDUCE = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var NS = 'http://www.w3.org/2000/svg';

  // ------------------------------------------------------------------ small utilities
  function $(sel, ctx) { return (ctx || document).querySelector(sel); }
  function $$(sel, ctx) { return Array.prototype.slice.call((ctx || document).querySelectorAll(sel)); }
  function esc(s) {
    return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }
  function clamp(x, a, b) { return Math.max(a, Math.min(b, x)); }
  function num(x) { return typeof x === 'number' && isFinite(x); }
  function debounce(fn, ms) { var t; return function () { var a = arguments, self = this; clearTimeout(t); t = setTimeout(function () { fn.apply(self, a); }, ms); }; }
  function fmtInt(n) { return num(n) ? Math.round(n).toLocaleString('en-US') : '\u2013'; }
  function fmtPct(x, d) { return num(x) ? (100 * x).toFixed(d || 0) + '%' : '\u2013'; }
  function fmtK(n) {
    if (!num(n)) return '\u2013';
    if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e7 ? 0 : 1) + 'M';
    if (n >= 1e4) return Math.round(n / 1e3) + 'k';
    return fmtInt(n);
  }
  function fmtDur(s) { if (!num(s)) return '\u2013'; var m = Math.floor(s / 60), r = Math.round(s % 60); if (r === 60) { m += 1; r = 0; } return m + ':' + (r < 10 ? '0' : '') + r; }
  var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  var MONTHS_LONG = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  function parseDate(s) { var p = String(s).split('-'); return new Date(Date.UTC(+p[0], +p[1] - 1, +p[2])); }
  function fmtDate(s, long) { var d = parseDate(s); return d.getUTCDate() + ' ' + (long ? MONTHS_LONG : MONTHS)[d.getUTCMonth()] + ' ' + d.getUTCFullYear(); }
  function plural(n, one, many) { return fmtInt(n) + ' ' + (n === 1 ? one : (many || one + 's')); }

  // Data frames arrive as columns (R: ww_to_json); turn them into rows.
  function rows(df) {
    if (!df) return [];
    if (Array.isArray(df)) return df;
    var keys = Object.keys(df);
    if (!keys.length) return [];
    var n = Array.isArray(df[keys[0]]) ? df[keys[0]].length : 0, out = new Array(n);
    for (var i = 0; i < n; i++) {
      var r = {};
      for (var k = 0; k < keys.length; k++) { var col = df[keys[k]]; r[keys[k]] = Array.isArray(col) ? col[i] : col; }
      out[i] = r;
    }
    return out;
  }

  // a preview button for any song with a Spotify id (see Player)
  function playBtn(t, size, label) {
    if (!t || !/^[0-9A-Za-z]{22}$/.test(String(t.sid || ''))) return '';
    return '<button type="button" class="ww-play is-' + (size || 'sm') + (label === false ? '' : ' has-label') + '" data-action="preview" data-sid="' + esc(t.sid) + '" data-name="' + esc(t.name) + '" data-artists="' + esc(t.artists || '') + '" aria-label="Play a preview of ' + esc(t.name) + '" title="Play a 30-second preview">' +
      '<span class="ww-play-icon">' + icon('play', 14) + '</span>' + (label === false ? '' : '<span>' + (label || 'Preview') + '</span>') + '</button>';
  }
  function coverHtml(t, size) {
    var name = t && t.name ? String(t.name) : '';
    var m = name.replace(/^[^0-9A-Za-z\u00c0-\uffff]+/, '');
    var ch = m ? Array.from(m)[0].toUpperCase() : '\u266a';
    var src = (t && t.sid && coverSrc(t.sid)) || (t && t.url) || '';
    var img = src ? '<img src="' + esc(src) + '" alt="" loading="lazy" decoding="async" referrerpolicy="no-referrer" onerror="this.remove()">' : '';
    return '<span class="ww-cover ww-cover--' + (size || 'md') + ' ww-cv-' + ((t && t.cover) || 0) + (img ? ' has-img' : '') + '" aria-hidden="true"><b>' + esc(ch) + '</b>' + img + '</span>';
  }
  // stored album covers (R/media.R): an address, or the image itself in the HTML file
  function coverSrc(sid) { var m = App.media && App.media.covers; return (m && m[sid]) || null; }
  // covers drawn in R (the story cards) carry their song's id: the image is added here
  function hydrate(root) {
    if (!App.media || !App.media.covers) return;
    $$('.ww-cover[data-sid]:not(.has-img)', root || App.root).forEach(function (c) {
      var src = coverSrc(c.getAttribute('data-sid'));
      if (!src) return;
      var img = document.createElement('img');
      img.alt = ''; img.loading = 'lazy'; img.decoding = 'async'; img.referrerPolicy = 'no-referrer';
      img.onerror = function () { img.remove(); };
      img.src = src;
      c.appendChild(img); c.classList.add('has-img');
    });
  }

  var ICON = {
    play: '<path d="M7 4.5v15l13-7.5z" fill="currentColor" stroke="none"/>',
    pause: '<path d="M7 4h3.5v16H7zM13.5 4H17v16h-3.5z" fill="currentColor" stroke="none"/>',
    up: '<path d="M12 19V5M6 11l6-6 6 6"/>',
    down: '<path d="M12 5v14M6 13l6 6 6-6"/>',
    sound: '<path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor" stroke="none"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>',
    mute: '<path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor" stroke="none"/><path d="M16 9.5l5 5M21 9.5l-5 5"/>'
  };
  function icon(name, size) {
    return '<svg class="ww-i" width="' + (size || 16) + '" height="' + (size || 16) + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">' + ICON[name] + '</svg>';
  }

  // ------------------------------------------------------------------ count-ups (LUM-P-02: end on the true value)
  function countUp(el, instant) {
    var target = parseFloat(el.getAttribute('data-target'));
    if (!isFinite(target)) return;
    var dec = parseInt(el.getAttribute('data-decimals') || '0', 10);
    var pre = el.getAttribute('data-prefix') || '', suf = el.getAttribute('data-suffix') || '';
    var delay = parseFloat(el.getAttribute('data-delay') || '0') * 1000;
    var dur = 900;
    var plain = el.getAttribute('data-plain') === '1';
    var fmt = function (v) { return pre + (plain ? Math.round(v).toString() : v.toLocaleString('en-US', { minimumFractionDigits: dec, maximumFractionDigits: dec })) + suf; };
    if (el._raf) cancelAnimationFrame(el._raf);
    if (REDUCE || instant || App.capture) { el.textContent = fmt(target); return; }
    var from = parseFloat(el.getAttribute('data-from') || '0') || 0, start = null;
    el.textContent = fmt(from);
    function step(ts) {
      if (start === null) start = ts + delay;
      var t = clamp((ts - start) / dur, 0, 1);
      el.textContent = fmt(from + (target - from) * (1 - Math.pow(1 - t, 3)));
      if (t < 1) el._raf = requestAnimationFrame(step); else el.textContent = fmt(target);
    }
    el._raf = requestAnimationFrame(step);
  }

  // ------------------------------------------------------------------ speed: sizes, lazy sections
  // A chart learns its box size from a ResizeObserver (after the browser's own layout pass), never
  // from clientWidth in the middle of DOM writes, which forces a synchronous reflow of the whole page.
  var Sizes = {
    map: new WeakMap(), cbs: new WeakMap(), ro: null,
    watch: function (el, cb) {
      var self = this;
      if (!this.ro && 'ResizeObserver' in window) {
        this.ro = new ResizeObserver(function (entries) {
          entries.forEach(function (en) {
            var w = Math.round(en.contentRect.width), h = Math.round(en.contentRect.height), prev = self.map.get(en.target);
            if (prev && prev.w === w && prev.h === h) return;
            self.map.set(en.target, { w: w, h: h });
            var f = self.cbs.get(en.target);
            if (f && w > 0) f();
          });
        });
      }
      if (this.ro && !this.cbs.has(el)) { this.cbs.set(el, cb); this.ro.observe(el); }
    }
  };
  // the size of a chart box, or null (then `redraw` runs once the size is known)
  function sizeOf(box, redraw) {
    var s = Sizes.map.get(box);
    if (s && s.w > 0) return s;
    Sizes.watch(box, redraw);
    return Sizes.ro ? null : { w: box.clientWidth, h: box.clientHeight };
  }

  // Chapters render when they come near the viewport; a period switch only marks them out of date.
  var Lazy = {
    fns: {}, near: {}, dirty: {},
    register: function (id, fn) { this.fns[id] = fn; this.dirty[id] = true; if (this.io) this.watch(id); },
    watch: function (id) { var el = document.getElementById(id); if (el) this.io.observe(el); },
    init: function () {
      var self = this;
      if (!('IntersectionObserver' in window)) { this.flush(); return; }
      this.io = new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          var id = en.target.id;
          self.near[id] = en.isIntersecting;
          if (en.isIntersecting && self.dirty[id]) self.run(id);
        });
      }, { rootMargin: '900px 0px 900px 0px' });
      Object.keys(this.fns).forEach(function (id) { self.watch(id); });
    },
    run: function (id) {
      this.dirty[id] = false;
      try { this.fns[id](); } catch (e) { if (window.console) console.error('WorldWrapped:', id, e); }
    },
    invalidate: function () {
      var self = this;
      Object.keys(this.fns).forEach(function (id) { self.dirty[id] = true; if (self.near[id] || !self.io) self.run(id); });
    },
    flush: function () { var self = this; Object.keys(this.fns).forEach(function (id) { if (self.dirty[id]) self.run(id); }); }
  };

  // Effects: "lite" drops backdrop blur and the ambient animation (software-rendered GPUs, like
  // sandboxes and remote desktops, repaint those on every frame). ?lite / ?full or the footer switch
  // override the automatic choice.
  function softwareGpu() {
    try {
      var c = document.createElement('canvas'), gl = c.getContext('webgl') || c.getContext('experimental-webgl');
      if (!gl) return true;
      var dbg = gl.getExtension('WEBGL_debug_renderer_info');
      var r = String(gl.getParameter(dbg ? dbg.UNMASKED_RENDERER_WEBGL : gl.RENDERER));
      var lose = gl.getExtension('WEBGL_lose_context'); if (lose) lose.loseContext();
      return /swiftshader|llvmpipe|softpipe|software|basic render/i.test(r);
    } catch (e) { return false; }
  }
  function initEffects() {
    var r = App.root;
    if (!r.getAttribute('data-effects')) {
      var low = (navigator.deviceMemory && navigator.deviceMemory <= 2) || (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 2);
      r.setAttribute('data-effects', low || softwareGpu() ? 'lite' : 'full');
      r.setAttribute('data-effects-auto', '1');
    }
    setSeg('effects', r.getAttribute('data-effects'));
  }
  function setEffects(v) {
    App.root.setAttribute('data-effects', v);
    App.root.removeAttribute('data-effects-auto');
    try { localStorage.setItem('ww-effects', v); } catch (e) { /* storage may be blocked */ }
    toast(v === 'lite' ? 'Lite effects: no blur, no ambient motion' : 'Full effects');
  }

  // ------------------------------------------------------------------ transports (taiga delivery model)
  function LocalTransport(data) {
    var handlers = {
      market: function (m) {
        var p = data.periods[m.period];
        return (p && p.markets && p.markets[m.code]) || { code: m.code, empty: true };
      },
      search: function (m) {
        var q = String(m.query || '').toLowerCase().trim();
        if (!q) return [];
        return data.periods[m.period].tracks.filter(function (t) {
          return String(t.name).toLowerCase().indexOf(q) >= 0 || String(t.artists).toLowerCase().indexOf(q) >= 0;
        }).sort(function (a, b) { return a.id - b.id; }).slice(0, 12);
      },
      record: function (m) {
        var p = data.periods[m.period], t = p.byId[m.track];
        if (!t || t.charts == null) return null;
        return { track: t, charts: t.charts };
      }
    };
    this.request = function (kind, msg) {
      return new Promise(function (resolve, reject) {
        try { resolve(handlers[kind](msg)); } catch (e) { reject(e); }
      });
    };
  }

  function ShinyTransport(root) {
    var seq = 0, pending = {}, queue = [], ready = false;
    function shiny() { return window.Shiny; }
    function send(req) { shiny().setInputValue('ww_msg', req, { priority: 'event' }); }
    function flush() { ready = true; var q = queue; queue = []; q.forEach(send); }
    function attach() {
      var S = shiny();
      if (!S || attach.done) return;
      attach.done = true;
      S.addCustomMessageHandler('ww-msg', function (m) {
        var r = JSON.parse(m.json);
        var p = pending[r.id];
        if (!p) return;
        delete pending[r.id];
        if (r.ok) p.resolve(r.data); else p.reject(new Error(r.error || 'request failed'));
      });
      var jq = window.jQuery;
      if (jq) {
        jq(document).on('shiny:connected', function () {
          // re-send what was in flight when the connection dropped (DLV-11)
          Object.keys(pending).forEach(function (id) { queue.push(pending[id].req); });
          flush();
        });
        jq(document).on('shiny:disconnected', function () { ready = false; });
      }
      if (S.shinyapp && S.shinyapp.isConnected && S.shinyapp.isConnected()) flush();
    }
    attach();
    if (!attach.done) document.addEventListener('DOMContentLoaded', attach);
    this.request = function (kind, msg) {
      attach();
      return new Promise(function (resolve, reject) {
        var id = 'r' + (++seq);
        var req = Object.assign({ id: id, kind: kind }, msg);
        pending[id] = { resolve: resolve, reject: reject, req: req };
        if (ready) send(req); else queue.push(req);
      });
    };
  }

  // ------------------------------------------------------------------ the app
  var App = { root: null, data: null, meta: null, period: null, transport: null, capture: false, cache: {},
              segHandlers: {}, actions: {}, hash: {} };

  function normalise(data) {
    var meta = data.meta;
    meta.periods = rows(meta.periods);
    meta.markets = rows(meta.markets);
    meta.features = rows(meta.features);
    meta.marketBy = {};
    meta.markets.forEach(function (m) { meta.marketBy[m.code] = m; });
    meta.featureBy = {};
    meta.features.forEach(function (f) { meta.featureBy[f.key] = f; });
    Object.keys(data.periods).forEach(function (pid) {
      var p = data.periods[pid];
      ['tracks', 'artists', 'profiles', 'mood', 'momentum', 'spread'].forEach(function (k) { p[k] = rows(p[k]); });
      p.byId = {};
      p.tracks.forEach(function (t) { p.byId[t.id] = t; });
      p.profileBy = {};
      p.profiles.forEach(function (r) { p.profileBy[r.country] = r; });
      p.journey = p.journey || [];
      if (p.markets) Object.keys(p.markets).forEach(function (c) { normaliseMarket(p.markets[c]); });
    });
    return data;
  }
  function normaliseMarket(m) {
    if (!m || m._ok) return m;
    m.top = rows(m.top); m.only_here = rows(m.only_here); m._ok = true;
    return m;
  }
  function P() { return App.data.periods[App.period]; }
  function marketName(code) { var m = App.meta.marketBy[code]; return m ? m.name : code; }
  function feature(key) { return App.meta.featureBy[key]; }

  function request(kind, msg) {
    var key = kind + '|' + JSON.stringify(msg);
    if (kind !== 'search' && App.cache[key]) return App.cache[key];
    setBusy(1);
    var pr = App.transport.request(kind, msg).then(function (r) { setBusy(-1); return r; }, function (e) { setBusy(-1); delete App.cache[key]; throw e; });
    if (kind !== 'search') App.cache[key] = pr;
    return pr;
  }
  var busy = 0;
  function setBusy(d) { busy = Math.max(0, busy + d); var pill = $('.ww-pill', App.root); if (pill) pill.classList.toggle('is-busy', busy > 0); }

  // ------------------------------------------------------------------ segmented controls, binds
  function segValue(name) { var b = $('[data-seg="' + name + '"] [aria-checked="true"]', App.root); return b ? b.getAttribute('data-value') : null; }
  function setSeg(name, value) {
    $$('[data-seg="' + name + '"]', App.root).forEach(function (g) {
      $$('[role="radio"]', g).forEach(function (b) {
        var on = b.getAttribute('data-value') === value;
        b.setAttribute('aria-checked', on ? 'true' : 'false');
        b.tabIndex = on ? 0 : -1;
      });
    });
  }
  function initSegs() {
    App.root.addEventListener('click', function (e) {
      var b = e.target.closest('[data-seg] [role="radio"]');
      if (!b || !App.root.contains(b)) return;
      var g = b.closest('[data-seg]'), name = g.getAttribute('data-seg'), v = b.getAttribute('data-value');
      if (b.getAttribute('aria-checked') === 'true') return;
      setSeg(name, v);
      onSeg(name, v);
    });
    App.root.addEventListener('keydown', function (e) {
      var b = e.target.closest && e.target.closest('[data-seg] [role="radio"]');
      if (!b || ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].indexOf(e.key) < 0) return;
      var all = $$('[role="radio"]', b.closest('[data-seg]')), i = all.indexOf(b);
      var j = (i + (e.key === 'ArrowRight' || e.key === 'ArrowDown' ? 1 : -1) + all.length) % all.length;
      e.preventDefault();
      all[j].focus();
      all[j].click();
    });
  }
  function onSeg(name, v) {
    if (name === 'period') setPeriod(v);
    else if (name === 'sort') renderDominators(true);
    else if (name === 'mood') renderMood();
    else if (name === 'x' || name === 'y') renderScatter();
    else if (name === 'effects') setEffects(v);
    else (App.segHandlers[name] || function () {})(v);
  }

  function getPath(obj, path) { return path.split('.').reduce(function (o, k) { return o == null ? o : o[k]; }, obj); }
  function updateBinds(animate) {
    var p = P();
    var ctx = { overview: p.overview, period: p.period, story: p.story, note: App.notes || {} };
    $$('[data-bind]', App.root).forEach(function (el) {
      var v = getPath(ctx, el.getAttribute('data-bind'));
      if (v == null) return;
      if (el.classList.contains('ww-count')) {
        el.setAttribute('data-target', v);
        if (animate) countUp(el); else countUp(el, true);
      } else el.textContent = typeof v === 'number' ? fmtInt(v) : v;
    });
  }

  // ------------------------------------------------------------------ period
  function setPeriod(pid, opts) {
    if (!App.data.periods[pid]) pid = App.meta.default_period;
    var changed = pid !== App.period;
    App.period = pid;
    App.root.setAttribute('data-period', pid);
    setSeg('period', pid);
    App.notes = {};
    Story.setDeck(pid);
    App.domLimit = 10;
    Lazy.invalidate();
    updateBinds(changed && !(opts && opts.initial));
    if (changed && !(opts && opts.initial)) toast('Showing ' + (pid === 'all' ? 'all periods' : pid) + ' \u00b7 ' + P().period.range);
    writeHash();
  }

  // ------------------------------------------------------------------ navigation chrome
  function initChrome() {
    var nav = $('.ww-nav', App.root), bar = $('.ww-progress i', App.root), pill = $('.ww-pill', App.root), hero = $('.ww-hero', App.root);
    var links = $$('.ww-links a', App.root);
    var heroH = 600, docH = 1, ticking = false, state = {};
    function measure() { heroH = hero ? hero.offsetHeight : 600; docH = document.documentElement.scrollHeight - window.innerHeight; }
    function flip(el, cls, on, key) { if (el && state[key] !== on) { state[key] = on; el.classList.toggle(cls, on); } }
    function update() {
      ticking = false;
      var y = window.scrollY || document.documentElement.scrollTop;
      flip(nav, 'is-scrolled', y > 8, 'nav');
      flip(pill, 'is-hidden', y < heroH * 0.55, 'pill');
      if (bar) bar.style.transform = 'scaleX(' + (docH > 0 ? clamp(y / docH, 0, 1) : 0).toFixed(4) + ')';
    }
    window.addEventListener('scroll', function () { if (!ticking) { ticking = true; requestAnimationFrame(update); } }, { passive: true });
    if ('ResizeObserver' in window) new ResizeObserver(function () { measure(); update(); }).observe(document.body);
    else window.addEventListener('resize', debounce(function () { measure(); update(); }, 150));
    measure(); update();
    if ('IntersectionObserver' in window) {
      var io = new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          if (!en.isIntersecting) return;
          var id = en.target.id;
          links.forEach(function (a) { a.setAttribute('aria-current', a.getAttribute('data-section') === id ? 'true' : 'false'); });
        });
      }, { rootMargin: '-45% 0px -50% 0px' });
      $$('main > section[id]', App.root).forEach(function (s) { io.observe(s); });
    }
    App.root.addEventListener('click', function (e) {
      var a = e.target.closest('[data-action]');
      if (!a || !App.root.contains(a)) return;
      var act = a.getAttribute('data-action');
      if (act === 'goto') {
        var href = a.getAttribute('href') || '';
        var target = href.charAt(0) === '#' ? document.getElementById(href.slice(1)) : null;
        if (target) { e.preventDefault(); Story.exitFull(); scrollToEl(target); }
      } else if (act === 'theme') toggleTheme();
      else if (act === 'print') window.print();
      else if (act === 'share') share();
      else if (act === 'play-story') Story.play();
      else if (act === 'story-next') Story.go(Story.index + 1, true);
      else if (act === 'story-prev') Story.go(Story.index - 1, true);
      else if (act === 'story-pause') Story.togglePause();
      else if (act === 'story-full') Story.toggleFull();
      else if (act === 'more-dominators') { App.domLimit = Math.min((App.domLimit || 10) + 10, 50); renderDominators(false); }
      else if (act === 'more-market') { Markets.limit = Markets.limit === 8 ? 15 : 8; Markets.renderTop(); }
      else if (act === 'close-sheet') Sheet.close();
      else if (act === 'track') { var id = +a.getAttribute('data-track'); if (id) Sheet.open(id); }
      else if (act === 'preview') { e.preventDefault(); e.stopPropagation(); Player.open({ sid: a.getAttribute('data-sid'), name: a.getAttribute('data-name'), artists: a.getAttribute('data-artists') }); }
      else if (act === 'player-close') Player.close();
      else if (act === 'player-toggle') Player.toggle();
      else if (act === 'sound-toggle') Player.toggleSound();
      else if (App.actions[act]) App.actions[act](a, e);
    });
  }
  function scrollToEl(el) {
    var y = el.getBoundingClientRect().top + window.scrollY - (el.id === 'top' ? 60 : 0);
    window.scrollTo({ top: el.id === 'top' ? 0 : y, behavior: REDUCE ? 'auto' : 'smooth' });
  }

  function toggleTheme() {
    var t = App.root.getAttribute('data-theme') === 'paper' ? 'dark' : 'paper';
    App.root.setAttribute('data-theme', t);
    try { localStorage.setItem('ww-theme', t); } catch (e) { /* storage may be blocked */ }
    toast(t === 'paper' ? 'Paper theme' : 'Cinema theme');
  }

  function toast(msg) {
    var box = $('.ww-toasts', App.root);
    if (!box || App.booting) return;
    var t = document.createElement('div');
    t.className = 'ww-toast';
    t.textContent = msg;
    box.appendChild(t);
    setTimeout(function () { t.classList.add('is-out'); setTimeout(function () { t.remove(); }, 320); }, 2200);
  }

  // share: the view travels in the hash (#p=2024&m=BR&v=WORLD)
  function writeHash() {
    if (App.booting) return;
    var h = 'p=' + App.period + '&m=' + Markets.code + '&v=' + Markets.versus;
    Object.keys(App.hash).forEach(function (k) { if (App.hash[k]) h += '&' + k + '=' + encodeURIComponent(App.hash[k]); });
    try { history.replaceState(null, '', '#' + h); } catch (e) { /* sandboxed frames */ }
  }
  function readHash() {
    var out = {};
    String(location.hash || '').replace(/^#/, '').split('&').forEach(function (kv) { var p = kv.split('='); if (p[0] && p[1]) out[p[0]] = decodeURIComponent(p[1]); });
    return out;
  }
  function share() {
    writeHash();
    var url = location.href;
    var done = function () { toast('Link copied'); };
    if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(url).then(done, function () { toast('Copy the address from the address bar'); });
    else toast('Copy the address from the address bar');
  }

  // tooltip
  var Tip = {
    show: function (html, x, y) {
      var t = $('.ww-tip', App.root);
      t.innerHTML = html;
      t.hidden = false;
      var w = t.offsetWidth, h = t.offsetHeight;
      var left = x + 16, top = y + 16;
      if (left + w > window.innerWidth - 8) left = x - w - 16;
      if (top + h > window.innerHeight - 8) top = y - h - 16;
      t.style.left = Math.max(8, left) + 'px';
      t.style.top = Math.max(8, top) + 'px';
    },
    hide: function () { var t = $('.ww-tip', App.root); if (t) t.hidden = true; }
  };

  // ------------------------------------------------------------------ Wrapped story
  var Story = {
    stage: null, deck: null, slides: [], index: 0, paused: false, visible: false,
    init: function () {
      this.stage = $('.ww-stage', App.root);
      if (!this.stage) return;
      var self = this;
      this.stage.addEventListener('animationend', function (e) {
        if (e.animationName === 'ww-story-fill' && e.target.classList.contains('is-current')) self.go(self.index + 1);
      });
      this.stage.addEventListener('click', function (e) {
        if (e.target.closest('a, button')) return;
        var span = e.target.closest('.ww-stage-progress span');
        if (span) { self.go(+span.getAttribute('data-i'), true); return; }
        if (!e.target.closest('.ww-deck')) return;
        var r = self.stage.getBoundingClientRect();
        self.go(self.index + (e.clientX - r.left < r.width / 3 ? -1 : 1), true);
      });
      $$('.ww-deck-index', App.root).forEach(function (ol) {
        ol.addEventListener('click', function (e) {
          var b = e.target.closest('[data-goto]');
          if (b) { self.go(+b.getAttribute('data-goto'), true); if (window.innerWidth < 900) scrollToEl(self.stage); }
        });
      });
      document.addEventListener('keydown', function (e) {
        var tag = e.target && e.target.tagName;
        if (/^(INPUT|SELECT|TEXTAREA)$/.test(tag) || Sheet.isOpen()) return;
        var full = self.stage.classList.contains('is-full');
        if (!full && !self.visible) return;
        if (e.key === 'ArrowRight') { e.preventDefault(); self.go(self.index + 1, true); }
        else if (e.key === 'ArrowLeft') { e.preventDefault(); self.go(self.index - 1, true); }
        else if (e.key === 'p' || e.key === 'P' || (e.key === ' ' && full)) { e.preventDefault(); self.togglePause(); }
        else if (e.key === 'f' || e.key === 'F') self.toggleFull();
        else if (e.key === 'm' || e.key === 'M') Player.toggleSound();
        else if (e.key === 'Escape') self.exitFull();
      });
      if ('IntersectionObserver' in window) {
        new IntersectionObserver(function (en) {
          self.visible = en[0].isIntersecting;
          self.stage.classList.toggle('is-offscreen', !self.visible);
          if (self.visible && !self.seen) { self.seen = true; self.go(self.index, false, true); }
          else self.sound();
        }, { threshold: 0.45 }).observe(this.stage);
      } else this.visible = true;
      if (App.capture) this.setPaused(true);
    },
    setDeck: function (pid) {
      if (!this.stage) return;
      if (!$('.ww-deck[data-period="' + pid + '"]', this.stage)) {
        var tpl = $('template[data-deck="' + pid + '"]', this.stage);
        if (tpl) { this.stage.insertBefore(tpl.content.cloneNode(true), $('.ww-stage-controls', this.stage)); hydrate(this.stage); }
      }
      $$('.ww-deck', this.stage).forEach(function (d) { d.hidden = d.getAttribute('data-period') !== pid; });
      $$('.ww-deck-index', App.root).forEach(function (d) { d.hidden = d.getAttribute('data-period') !== pid; });
      this.deck = $('.ww-deck[data-period="' + pid + '"]', this.stage);
      this.slides = this.deck ? $$('.ww-slide', this.deck) : [];
      var bar = $('.ww-stage-progress', this.stage);
      bar.innerHTML = this.slides.map(function (s, i) { return '<span data-i="' + i + '" title="' + esc(s.getAttribute('aria-label')) + '"></span>'; }).join('');
      this.index = 0;
      this.go(0, false, true);
    },
    go: function (i, user, force) {
      var n = this.slides.length;
      if (!n) return;
      if (i < 0) i = 0;
      if (i >= n) { if (!user) return; i = n - 1; }
      if (i === this.index && !force) return;
      var prev = this.slides[this.index];
      if (prev) prev.classList.remove('is-active');
      this.index = i;
      var s = this.slides[i];
      s.classList.add('is-active');
      $$('.ww-count', s).forEach(function (el) { countUp(el); });
      $$('.ww-stage-progress span', this.stage).forEach(function (b, k) {
        b.className = k < i ? 'is-done' : (k === i ? 'is-current' + (k === n - 1 ? ' is-last' : '') : '');
      });
      var accent = s.style.getPropertyValue('--accent');
      var pid = App.period;
      $$('.ww-deck-index[data-period="' + pid + '"] button', App.root).forEach(function (b, k) { b.setAttribute('aria-current', k === i ? 'true' : 'false'); });
      var c = $('.ww-stage-count', this.stage);
      if (c) c.textContent = (i + 1) + ' / ' + n;
      this.stage.style.setProperty('--accent', accent);
      this.sound();
    },
    // the card's song (or the last song of the deck so far) plays while the deck is on screen
    sound: function () {
      if (!this.visible && !this.stage.classList.contains('is-full')) { Player.leave('story'); return; }
      for (var j = this.index + 1; j < this.slides.length; j++) {
        var nx = this.slides[j].getAttribute('data-sid');
        if (nx) { Player.prefetch(nx); break; }
      }
      for (var k = this.index; k >= 0; k--) {
        var s = this.slides[k], sid = s && s.getAttribute('data-sid');
        if (sid) { Player.auto({ sid: sid, name: s.getAttribute('data-name'), artists: s.getAttribute('data-artists') }, 'story'); return; }
      }
    },
    setPaused: function (p) {
      this.paused = p;
      this.stage.classList.toggle('is-paused', p);
      var b = $('.ww-story-pause', this.stage);
      if (b) { b.innerHTML = icon(p ? 'play' : 'pause', 18); b.setAttribute('aria-label', p ? 'Resume autoplay' : 'Pause autoplay'); b.title = b.getAttribute('aria-label'); }
    },
    togglePause: function () { this.setPaused(!this.paused); },
    play: function () {
      this.go(0, true, true);
      this.setPaused(false);
      this.enterFull();
    },
    enterFull: function () {
      this.stage.classList.add('is-full');
      this.stage.parentNode.classList.add('is-full');
      this.stage.focus({ preventScroll: true });
      this.visible = true;
    },
    exitFull: function () {
      if (!this.stage || !this.stage.classList.contains('is-full')) return;
      this.stage.classList.remove('is-full');
      this.stage.parentNode.classList.remove('is-full');
    },
    toggleFull: function () { if (this.stage.classList.contains('is-full')) this.exitFull(); else this.enterFull(); }
  };

  // ------------------------------------------------------------------ At a glance
  function meterRow(label, value, width, colour) {
    return '<div class="ww-mini-row"><span>' + esc(label) + '</span><span class="ww-meter"><i style="width:' + clamp(width, 0, 100).toFixed(1) + '%;--c:' + (colour || 'var(--ww-accent)') + '"></i></span><b>' + esc(value) + '</b></div>';
  }
  function tile(name, html) { var t = $('[data-tile="' + name + '"]', App.root); if (!t) return; $$('.ww-tile-body', t).forEach(function (x) { x.remove(); }); var d = document.createElement('div'); d.className = 'ww-tile-body'; d.style.display = 'contents'; d.innerHTML = html; t.appendChild(d); }

  function renderOverview() {
    var p = P(), ov = p.overview, top = p.tracks[0], a = p.artists[0], d = p.dna;
    if (top) {
      tile('anthem',
        '<div class="ww-tile-big is-accent">' + esc(top.name) + '</div>' +
        '<p class="ww-tile-text">by <b>' + esc(top.artists) + '</b>. On the charts of <b>' + top.markets + ' of ' + ov.n_markets + '</b> countries' +
        (top.n1 ? ', #1 in ' + plural(top.n1, 'country', 'countries') : '') + ', with ' + fmtInt(top.points) + ' chart points.</p>' +
        '<div class="ww-spark" data-spark="anthem"></div>' +
        '<p class="ww-note">Countries with <b>' + esc(top.name) + '</b> on their chart, day by day. <button type="button" class="ww-link" data-action="track" data-track="' + top.id + '">Meet the song \u2192</button></p>');
      drawSpark($('[data-spark="anthem"]', App.root), p.spread, ov.n_markets);
      var at = $('[data-tile="anthem"]', App.root);
      if (at && Player.valid(top.sid)) { at.setAttribute('data-autoplay-sid', top.sid); at.setAttribute('data-name', top.name); at.setAttribute('data-artists', top.artists); Player.watch(at); }
    }
    if (a) {
      var mx = p.artists[0].points;
      tile('artist',
        '<div class="ww-tile-big">' + esc(a.artist) + '</div>' +
        '<p class="ww-tile-text">' + fmtInt(a.points) + ' chart points from ' + plural(a.tracks, 'song') + ', in ' + a.markets + ' countries.</p>' +
        '<div class="ww-mini">' + p.artists.slice(1, 5).map(function (r) { return meterRow(r.artist, fmtK(r.points), 100 * r.points / mx); }).join('') + '</div>');
    }
    var fc = function (k) { return feature(k).colour; };
    tile('vibe',
      '<div class="ww-tile-big">' + fmtPct(d.danceability) + ' <small>danceable</small></div>' +
      '<p class="ww-tile-text">The average chart entry, by Spotify\u2019s audio scores.</p>' +
      '<div class="ww-mini">' + ['energy', 'valence', 'acousticness', 'speechiness'].map(function (k) { return meterRow(feature(k).label, fmtPct(d[k]), 100 * d[k], fc(k)); }).join('') + '</div>');
    var rb = ov.reach || {};
    tile('reach',
      '<div class="ww-tile-big is-accent">' + fmtPct(ov.local_tracks) + '</div>' +
      '<p class="ww-tile-text">of the ' + fmtInt(ov.n_tracks) + ' songs charted in <b>one country only</b>. Most hits are local.</p>' +
      '<div class="ww-mini">' +
      meterRow('1 country', fmtPct(rb.one), 100 * (rb.one || 0)) +
      meterRow('2\u20139 countries', fmtPct(rb.few), 100 * (rb.few || 0)) +
      meterRow('10\u201349', fmtPct(rb.many, 1), 100 * (rb.many || 0)) +
      meterRow('50 or more', fmtPct(rb.most, 1), 100 * (rb.most || 0)) + '</div>');
    var g = (p.facts || {}).global_no1;
    if (g) {
      var gid = [].concat(g.id), gdays = [].concat(g.days), gt = p.byId[gid[0]];
      tile('global',
        '<div class="ww-tile-big">' + fmtInt(gdays[0]) + ' <small>days at #1</small></div>' +
        '<p class="ww-tile-text">' + (gt ? '<b>' + esc(gt.name) + '</b> by ' + esc(gt.artists) : 'One song') + ' held #1 on Spotify\u2019s Global Top 50 for ' + fmtInt(gdays[0]) + ' of ' + fmtInt(ov.n_days) + ' days. ' + plural(g.n_songs, 'song') + ' reached the global #1.</p>' +
        '<div class="ww-mini">' + gid.slice(1, 4).map(function (id, i) { var t = p.byId[id]; return meterRow(t ? t.name : '?', gdays[i + 1] + ' d', 100 * gdays[i + 1] / gdays[0]); }).join('') + '</div>');
    } else tile('global', '<p class="ww-empty">No Global Top 50 in this data.</p>');
    var habit = function (v, t) { return '<div class="ww-habit"><b>' + v + '</b><span>' + t + '</span></div>'; };
    tile('habits',
      '<p class="ww-tile-text">How the charts sound, on average across every chart entry of the period.</p>' +
      '<div class="ww-habits">' +
      habit(fmtPct(ov.explicit), 'of chart entries are explicit') +
      habit(fmtDur(ov.duration_s), 'minutes: the average song length') +
      habit(Math.round(d.tempo) + ' <small style="font-size:.45em">BPM</small>', 'the average tempo') +
      habit(fmtPct(ov.major), 'in a major key; the most common key is ' + esc(ov.top_key)) +
      '</div>');
  }

  function drawSpark(box, spread, max) {
    if (!box) return;
    var pts = rows(spread);
    if (!pts.length) { box.innerHTML = ''; return; }
    var sz = sizeOf(box, function () { drawSpark(box, P().spread, P().overview.n_markets); });
    if (!sz) return;
    var W = sz.w || 600, H = sz.h || 96, n = pts.length;
    var x = function (i) { return n > 1 ? (i / (n - 1)) * W : W / 2; }, y = function (v) { return H - 4 - (v / max) * (H - 12); };
    var line = pts.map(function (r, i) { return (i ? 'L' : 'M') + x(i).toFixed(1) + ',' + y(r.markets).toFixed(1); }).join('');
    var peak = pts.reduce(function (b, r, i) { return r.markets > pts[b].markets ? i : b; }, 0);
    box.innerHTML = '<svg viewBox="0 0 ' + W + ' ' + H + '" preserveAspectRatio="none" aria-hidden="true">' +
      '<path d="' + line + 'L' + W + ',' + H + 'L0,' + H + 'Z" style="fill:var(--ww-accent);opacity:.14"/>' +
      '<path d="' + line + '" style="fill:none;stroke:var(--ww-accent);stroke-width:2;vector-effect:non-scaling-stroke"/>' +
      '<circle cx="' + x(peak).toFixed(1) + '" cy="' + y(pts[peak].markets).toFixed(1) + '" r="4" style="fill:var(--ww-accent)"/>' +
      '<text x="' + clamp(x(peak), 40, W - 90).toFixed(1) + '" y="' + (y(pts[peak].markets) - 10).toFixed(1) + '">' + pts[peak].markets + ' countries, ' + esc(fmtDate(pts[peak].date)) + '</text></svg>';
  }

  // chart dominators
  function trackRow(t, rank, valHtml, barHtml, compact) {
    return '<button type="button" class="ww-row" role="listitem" data-action="track" data-track="' + t.id + '">' +
      '<span class="ww-row-rank">' + rank + '</span>' + coverHtml(t, compact ? 'sm' : 'md') +
      '<span class="ww-row-main"><b>' + esc(t.name) + '</b><span>' + esc(t.artists) + '</span></span>' +
      (barHtml != null ? '<span class="ww-row-bar">' + barHtml + '</span>' : '') +
      '<span class="ww-row-val">' + valHtml + '</span></button>';
  }
  function renderDominators(reset) {
    var p = P(), sort = segValue('sort') || 'points';
    if (reset) App.domLimit = 10;
    var list = p.tracks.filter(function (t) { return t.id <= 150; }).slice();
    var key = sort === 'markets' ? 'markets' : sort === 'n1' ? 'n1' : 'points';
    list.sort(function (a, b) { return (b[key] - a[key]) || (b.points - a.points); });
    var lim = App.domLimit || 10, n = p.overview.n_markets;
    var box = $('[data-list="dominators"]', App.root);
    box.innerHTML = list.slice(0, lim).map(function (t, i) {
      var val = key === 'markets' ? t.markets + '<small>countries</small>' : key === 'n1' ? t.n1 + '<small>#1 countries</small>' : fmtK(t.points) + '<small>points</small>';
      var bar = '<span>' + t.markets + ' of ' + n + ' countries</span><span class="ww-meter"><i style="width:' + (100 * t.markets / n).toFixed(1) + '%"></i></span>';
      return trackRow(t, i + 1, val, bar);
    }).join('');
    var more = $('[data-action="more-dominators"]', App.root);
    if (more) more.hidden = lim >= 50;
    App.notes = App.notes || {};
    App.notes.dominators = (key === 'points' ? 'Chart points: 50 a day at #1, down to 1 at #50, in every country.' : key === 'markets' ? 'Reach: the number of country charts a song appeared on.' : '#1s: the number of countries where the song reached #1.') + ' Showing ' + Math.min(lim, list.length) + ' of the top ' + list.length + '.';
    var note = $('[data-bind="note.dominators"]', App.root);
    if (note) note.textContent = App.notes.dominators;
  }

  function initSearch() {
    var input = $('[data-search="tracks"]', App.root), box = $('.ww-search-results', App.root);
    if (!input) return;
    var run = debounce(function () {
      var q = input.value.trim();
      if (q.length < 2) { box.hidden = true; box.innerHTML = ''; return; }
      var p = P();
      request('search', { period: App.period, query: q }).then(function (res) {
        res = rows(res);
        if (input.value.trim() !== q) return;
        var scope = App.mode === 'shiny' ? 'Searching all ' + fmtInt(p.n_songs) + ' songs of the period (server).' :
          'Searching the ' + fmtInt(p.tracks.length) + ' biggest songs embedded in this file. The Shiny app searches all ' + fmtInt(p.n_songs) + '.';
        box.innerHTML = (res.length ? '<div class="ww-rows is-compact">' + res.map(function (t, i) {
          return trackRow(t, '\u2022', t.markets + '<small>countries</small>', null, true);
        }).join('') + '</div>' : '<p class="ww-empty">No song or artist matches \u201c' + esc(q) + '\u201d.</p>') + '<p class="ww-note">' + scope + '</p>';
        box.hidden = false;
      }, function () { box.hidden = false; box.innerHTML = '<p class="ww-empty">Search is unavailable right now.</p>'; });
    }, 220);
    input.addEventListener('input', run);
    input.addEventListener('keydown', function (e) { if (e.key === 'Escape') { input.value = ''; box.hidden = true; } });
  }

  // ------------------------------------------------------------------ Journey: one dot per country
  var Journey = {
    step: 0, dots: {}, steps: [],
    init: function () {
      this.box = $('[data-dots="journey"]', App.root);
      this.axis = $('[data-axis="journey"]', App.root);
      this.legend = $('[data-legend="journey"]', App.root);
      this.stepsBox = $('[data-steps="journey"]', App.root);
      var self = this;
      this.box.addEventListener('mousemove', function (e) {
        var d = e.target.closest('.ww-mdot');
        if (!d) { Tip.hide(); return; }
        var code = d.getAttribute('data-code'), r = P().profileBy[code], st = self.steps[self.step];
        var val = st && st.metric ? '<span>' + esc(self.metricLabel(st.metric)) + ': ' + self.fmt(st.metric, r[st.metric]) + '</span>' : '<span>' + esc(r.region) + '</span>';
        Tip.show('<b>' + esc(r.flag || '') + ' ' + esc(r.name) + '</b>' + val, e.clientX, e.clientY);
      });
      this.box.addEventListener('mouseleave', Tip.hide);
    },
    metricLabel: function (m) { return m === 'local_tracks' ? 'Local songs' : feature(m).label; },
    colour: function (m) { return m === 'local_tracks' ? 'var(--ww-accent)' : feature(m).colour; },
    fmt: function (m, v) { return fmtPct(v); },
    build: function () {
      if (!this.box) return;
      var p = P(), self = this;
      this.steps = p.journey || [];
      this.markets = p.profiles.filter(function (r) { return r.country !== 'GLOBAL' && r.days >= 7; });
      // step cards (text is written in R: ww_journey_steps())
      var cards = $$('.ww-step', this.stepsBox);
      if (cards.length !== this.steps.length || this.builtFor !== App.period) {
        this.stepsBox.innerHTML = this.steps.map(function (s, i) {
          return '<div class="ww-step" data-step="' + i + '"><div class="ww-step-card"><p class="ww-label">Step ' + (i + 1) + '</p><h3>' + esc(s.title) + '</h3><p>' + s.body + '</p></div></div>';
        }).join('');
      }
      this.builtFor = App.period;
      // dots: keep the element of a country across periods so it glides to its new place
      var keep = {};
      this.markets.forEach(function (r) {
        var d = self.dots[r.country];
        if (!d) {
          d = document.createElement('span');
          d.className = 'ww-mdot';
          d.setAttribute('data-code', r.country);
          d.textContent = r.country;
          self.box.appendChild(d);
          self.dots[r.country] = d;
        }
        keep[r.country] = true;
      });
      Object.keys(this.dots).forEach(function (c) { if (!keep[c]) { self.dots[c].remove(); delete self.dots[c]; } });
      this.observe();
      this.setStep(Math.min(this.step, Math.max(0, this.steps.length - 1)), true);
    },
    observe: function () {
      var self = this;
      if (this.io) this.io.disconnect();
      if (!('IntersectionObserver' in window)) return;
      this.io = new IntersectionObserver(function (entries) {
        entries.forEach(function (en) { if (en.isIntersecting) self.setStep(+en.target.getAttribute('data-step')); });
      }, { rootMargin: '-45% 0px -45% 0px' });
      $$('.ww-step', this.stepsBox).forEach(function (s) { self.io.observe(s); });
    },
    setStep: function (i, force) {
      if (i === this.step && !force) return;
      this.step = i;
      $$('.ww-step', this.stepsBox).forEach(function (s, k) { s.classList.toggle('is-active', k === i); });
      this.layout();
    },
    layout: function () {
      var st = this.steps[this.step];
      if (!st || !this.box) return;
      var self = this, sz = sizeOf(this.box, function () { self.layout(); });
      if (!sz) return;
      var W = sz.w, H = sz.h;
      if (!W || !H) return;
      var n = this.markets.length;
      var s = clamp(Math.floor(Math.sqrt((W * H) / (n * 3.2))), W < 500 ? 18 : 22, 34);
      this.box.style.setProperty('--s', s + 'px');
      this.box.classList.toggle('is-tiny', s < 20);
      $$('.ww-region-label', this.box).forEach(function (l) { l.remove(); });
      if (st.layout === 'regions') this.layoutRegions(W, H, s); else this.layoutAxis(st, W, H, s);
    },
    place: function (code, x, y, colour, k) {
      var d = this.dots[code];
      if (!d) return;
      d.style.setProperty('--x', x.toFixed(1) + 'px');
      d.style.setProperty('--y', y.toFixed(1) + 'px');
      d.style.setProperty('--c', colour);
      d.style.setProperty('--dl', REDUCE ? '0s' : (k * 0.006).toFixed(3) + 's');
    },
    layoutRegions: function (W, H, s) {
      var self = this, order = App.meta.regions;
      var groups = {};
      this.markets.forEach(function (r) { (groups[r.region] = groups[r.region] || []).push(r); });
      var regs = order.filter(function (g) { return groups[g]; }).sort(function (a, b) { return groups[b].length - groups[a].length; });
      var gap = s * 1.14, weights = regs.map(function (g) { return Math.sqrt(groups[g].length); });
      var total = weights.reduce(function (a, b) { return a + b; }, 0), x0 = 0, base = H - s / 2 - 6;
      var regionColour = ['#2997ff', '#bf5af2', '#ff375f', '#ff9f0a', '#0f9b8e', '#8e8e93'];
      regs.forEach(function (g, gi) {
        var colW = W * weights[gi] / total, list = groups[g].sort(function (a, b) { return a.name < b.name ? -1 : 1; });
        var cols = clamp(Math.floor((colW - s * 0.6) / gap), 1, list.length);
        var rowsN = Math.ceil(list.length / cols), cx = x0 + colW / 2;
        list.forEach(function (r, k) {
          var rr = Math.floor(k / cols), inRow = Math.min(cols, list.length - rr * cols), c = k % cols;
          var x = cx + (c - (inRow - 1) / 2) * gap, y = base - rr * gap;
          self.place(r.country, x, y, regionColour[gi % regionColour.length], k);
          self.dots[r.country].classList.remove('is-hot', 'is-dim');
        });
        var l = document.createElement('div');
        l.className = 'ww-region-label';
        l.style.left = cx + 'px';
        l.style.width = Math.max(60, colW - 4) + 'px';
        l.style.top = Math.max(0, base - (rowsN - 1) * gap - s / 2 - (colW < 110 ? 60 : 46)) + 'px';
        l.innerHTML = esc(g) + '<small>' + plural(list.length, 'country', 'countries') + '</small>';
        self.box.appendChild(l);
        x0 += colW;
      });
      this.axis.style.opacity = 0;
      this.legend.innerHTML = '<span>Each dot is one country\u2019s Top 50, grouped by region</span>';
    },
    layoutAxis: function (st, W, H, s) {
      var self = this, m = st.metric;
      var vals = this.markets.filter(function (r) { return num(r[m]); });
      var lo = Math.min.apply(null, vals.map(function (r) { return r[m]; })), hi = Math.max.apply(null, vals.map(function (r) { return r[m]; }));
      var pad = (hi - lo) * 0.04 || 0.01;
      lo -= pad; hi += pad;
      var colour = this.colour(m);
      var hot = {};
      var byVal = vals.slice().sort(function (a, b) { return b[m] - a[m]; });
      byVal.slice(0, 3).forEach(function (r) { hot[r.country] = true; });
      hot[byVal[byVal.length - 1].country] = true;
      // Wilkinson dot plot: countries stacked upward from the axis in bins of one dot width.
      // Dots shrink only if the tallest stack would not fit.
      var size = s, bins, xs;
      for (var tries = 0; tries < 12; tries++) {
        var bw = size * 1.06, nb = Math.max(1, Math.floor(W / bw));
        xs = function (v) { return ((v - lo) / (hi - lo)) * W; };
        bins = {};
        vals.forEach(function (r) { var b = clamp(Math.floor(xs(r[m]) / bw), 0, nb - 1); (bins[b] = bins[b] || []).push(r); });
        var tallest = Math.max.apply(null, Object.keys(bins).map(function (k) { return bins[k].length; }));
        if (tallest * bw <= H - 8 || size <= 18) break;
        size -= 2;
      }
      this.box.style.setProperty('--s', size + 'px');
      this.box.classList.toggle('is-tiny', size < 20);
      var bwF = size * 1.06, base = H - size / 2 - 2, k = 0;
      Object.keys(bins).forEach(function (b) {
        bins[b].sort(function (a, c) { return a[m] - c[m]; }).forEach(function (r, j) {
          var t = (r[m] - lo) / (hi - lo);
          self.place(r.country, (+b + 0.5) * bwF, base - j * bwF, 'color-mix(in srgb, ' + colour + ' ' + Math.round(35 + 65 * t) + '%, var(--ww-bg-3))', k++);
          self.dots[r.country].classList.toggle('is-hot', !!hot[r.country]);
          self.dots[r.country].classList.remove('is-dim');
        });
      });
      var f = m === 'local_tracks' ? { low: 'more global', high: 'more local' } : feature(m);
      var world = num(st.world) ? st.world : null;
      this.axis.innerHTML = '<span class="is-low">\u2190 ' + esc(f.low) + ' \u00b7 ' + fmtPct(lo + pad) + '</span>' +
        (world != null && world > lo && world < hi ? '<span class="is-world" style="left:' + xs(world).toFixed(1) + 'px">World ' + fmtPct(world) + '</span>' : '') +
        '<span class="is-high">' + fmtPct(hi - pad) + ' \u00b7 ' + esc(f.high) + ' \u2192</span>';
      this.axis.style.opacity = 1;
      this.legend.innerHTML = '<span class="is-scale"><i style="--c:linear-gradient(90deg, color-mix(in srgb, ' + colour + ' 35%, var(--ww-bg-3)), ' + colour + ')"></i>' + esc(this.metricLabel(m)) + '</span><span><i style="--c:var(--ww-text)"></i>Named in the text</span>';
      $$('.is-scale i', this.legend).forEach(function (i) { i.style.background = i.style.getPropertyValue('--c'); });
    }
  };

  // ------------------------------------------------------------------ Trends: mood line chart
  function renderMood() {
    var box = $('[data-chart="mood"]', App.root);
    if (!box) return;
    var p = P(), data = p.mood, sel = segValue('mood') || 'all';
    if (!data.length) { box.innerHTML = '<p class="ww-empty">No daily data for this period.</p>'; return; }
    var keys = ['danceability', 'energy', 'valence'];
    var shown = sel === 'all' ? keys : [sel];
    var sz = sizeOf(box, renderMood);
    if (!sz) return;
    var W = sz.w || 900, H = sz.h || 380, L = 44, R = 16, T = 34, B = 30;
    var lo = Infinity, hi = -Infinity;
    data.forEach(function (r) { shown.forEach(function (k) { if (r[k] < lo) lo = r[k]; if (r[k] > hi) hi = r[k]; }); });
    var padY = (hi - lo) * 0.12 || 0.02; lo -= padY; hi += padY;
    var t0 = parseDate(data[0].date).getTime(), t1 = parseDate(data[data.length - 1].date).getTime();
    var x = function (d) { return L + ((parseDate(d).getTime() - t0) / Math.max(1, t1 - t0)) * (W - L - R); };
    var y = function (v) { return T + (1 - (v - lo) / (hi - lo)) * (H - T - B); };
    var svg = '<svg viewBox="0 0 ' + W + ' ' + H + '" aria-hidden="true"><g class="ww-grid">';
    for (var g = 0; g <= 4; g++) {
      var v = lo + (hi - lo) * g / 4, yy = y(v);
      svg += '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + yy.toFixed(1) + '" y2="' + yy.toFixed(1) + '"/><text x="' + (L - 8) + '" y="' + (yy + 4).toFixed(1) + '" text-anchor="end">' + fmtPct(v) + '</text>';
    }
    // month ticks
    var d0 = parseDate(data[0].date), months = [];
    var cur = new Date(Date.UTC(d0.getUTCFullYear(), d0.getUTCMonth() + 1, 1));
    while (cur.getTime() <= t1) { months.push(new Date(cur.getTime())); cur.setUTCMonth(cur.getUTCMonth() + 1); }
    var every = Math.max(1, Math.ceil(months.length / Math.max(2, Math.floor((W - L - R) / 90))));
    months.forEach(function (m, i) {
      if (i % every) return;
      var xx = L + ((m.getTime() - t0) / Math.max(1, t1 - t0)) * (W - L - R);
      svg += '<text x="' + xx.toFixed(1) + '" y="' + (H - 8) + '" text-anchor="middle">' + MONTHS[m.getUTCMonth()] + (m.getUTCMonth() === 0 || i === 0 ? ' ' + m.getUTCFullYear() : '') + '</text>';
    });
    svg += '</g>';
    keys.forEach(function (k) {
      if (shown.indexOf(k) < 0) return;
      var path = data.map(function (r, i) { return (i ? 'L' : 'M') + x(r.date).toFixed(1) + ',' + y(r[k]).toFixed(1); }).join('');
      if (sel !== 'all') svg += '<path class="ww-area" d="' + path + 'L' + x(data[data.length - 1].date).toFixed(1) + ',' + (H - B) + 'L' + L + ',' + (H - B) + 'Z" style="fill:' + feature(k).colour + '"/>';
      svg += '<path class="ww-line" d="' + path + '" style="stroke:' + feature(k).colour + '"/>';
    });
    // annotations (facts computed in R)
    var f = p.facts || {};
    var notes = [];
    if (f.peak_happy && shown.indexOf('valence') >= 0) notes.push({ d: f.peak_happy.date, v: f.peak_happy.valence, t: 'Happiest day', s: fmtDate(f.peak_happy.date) });
    if (f.low_happy && shown.indexOf('valence') >= 0) notes.push({ d: f.low_happy.date, v: f.low_happy.valence, t: 'Gloomiest day', s: fmtDate(f.low_happy.date) });
    notes.forEach(function (n) {
      var xx = x(n.d), yy = y(n.v), anchor = xx > W * 0.75 ? 'end' : xx < W * 0.25 ? 'start' : 'middle';
      var above = yy > T + 40;
      svg += '<g class="ww-annot"><circle cx="' + xx.toFixed(1) + '" cy="' + yy.toFixed(1) + '" r="5" style="stroke:' + feature('valence').colour + '"/>' +
        '<text x="' + xx.toFixed(1) + '" y="' + (above ? yy - 26 : yy + 22).toFixed(1) + '" text-anchor="' + anchor + '">' + esc(n.t) + '</text>' +
        '<text class="is-sub" x="' + xx.toFixed(1) + '" y="' + (above ? yy - 11 : yy + 37).toFixed(1) + '" text-anchor="' + anchor + '">' + esc(n.s) + ' \u00b7 ' + fmtPct(n.v) + '</text></g>';
    });
    svg += '<line class="ww-cross" x1="0" x2="0" y1="' + T + '" y2="' + (H - B) + '" style="display:none"/>';
    svg += '<g class="ww-legend-svg">';
    var lx = L;
    keys.forEach(function (k) {
      if (shown.indexOf(k) < 0) return;
      svg += '<circle cx="' + (lx + 5) + '" cy="10" r="5" style="fill:' + feature(k).colour + '"/><text x="' + (lx + 15) + '" y="14">' + esc(feature(k).label) + '</text>';
      lx += 30 + feature(k).label.length * 7.5;
    });
    svg += '</g></svg>';
    box.innerHTML = svg;
    var cross = $('.ww-cross', box);
    var times = data.map(function (r) { return parseDate(r.date).getTime(); });
    box.onmousemove = function (e) {
      var r = box.getBoundingClientRect(), px = (e.clientX - r.left) * (W / r.width);
      if (px < L || px > W - R) { cross.style.display = 'none'; Tip.hide(); return; }
      var t = t0 + ((px - L) / (W - L - R)) * (t1 - t0);
      var lo = 0, hi = times.length - 1;
      while (hi - lo > 1) { var mid = (lo + hi) >> 1; if (times[mid] < t) lo = mid; else hi = mid; }
      var best = Math.abs(times[lo] - t) <= Math.abs(times[hi] - t) ? lo : hi;
      var row = data[best], xx = x(row.date);
      cross.setAttribute('x1', xx); cross.setAttribute('x2', xx); cross.style.display = '';
      Tip.show('<b>' + esc(fmtDate(row.date, true)) + '</b>' + keys.map(function (k) {
        return '<div class="ww-tip-row"><span><i style="--c:' + feature(k).colour + '"></i>' + esc(feature(k).label) + '</span><b style="display:inline">' + fmtPct(row[k], 1) + '</b></div>';
      }).join(''), e.clientX, e.clientY);
    };
    box.onmouseleave = function () { cross.style.display = 'none'; Tip.hide(); };
    // the note under the chart, in plain language
    var note = '';
    if (f.peak_happy) {
      var t = p.byId[f.peak_happy.id];
      note = 'Happiness peaked on ' + fmtDate(f.peak_happy.date, true) + ' (' + fmtPct(f.peak_happy.valence) + ')' + (t ? ', when \u201c' + t.name + '\u201d by ' + t.artists + ' charted in ' + f.peak_happy.markets + ' countries.' : '.');
      if (f.low_happy) note += ' The gloomiest day was ' + fmtDate(f.low_happy.date, true) + ' (' + fmtPct(f.low_happy.valence) + ').';
    }
    App.notes = App.notes || {};
    App.notes.mood = note;
    var nb = $('[data-bind="note.mood"]', App.root);
    if (nb) nb.textContent = note;
  }

  function renderArtists() {
    var box = $('[data-list="artists"]', App.root), list = P().artists.slice(0, 10);
    if (!box) return;
    var mx = list.length ? list[0].points : 1;
    box.innerHTML = list.map(function (a, i) {
      return '<div class="ww-hbar"><span>' + (i + 1) + '. ' + esc(a.artist) + '<small>' + plural(a.markets, 'country', 'countries') + ' \u00b7 ' + plural(a.tracks, 'song') + '</small></span>' +
        '<span class="ww-meter"><i style="width:' + (100 * a.points / mx).toFixed(1) + '%"></i></span><b>' + fmtK(a.points) + '</b></div>';
    }).join('');
  }

  function renderMomentum() {
    var box = $('[data-list="momentum"]', App.root), p = P();
    if (!box) return;
    var list = p.momentum.slice(0, 8);
    box.innerHTML = list.length ? list.map(function (m, i) {
      var t = p.byId[m.id] || { id: m.id, name: '?', artists: '' };
      var val = '<span class="ww-move">#' + Math.round(m.rank_early) + ' ' + icon('up', 13) + ' #' + Math.round(m.rank_late) + '</span><small style="color:var(--ww-good)">+' + m.improvement.toFixed(1) + ' places</small>';
      return trackRow(t, i + 1, val, null, true);
    }).join('') : '<p class="ww-empty">Not enough days in this period to compare its two halves.</p>';
  }

  // ------------------------------------------------------------------ Countries
  var Markets = {
    code: 'BR', versus: 'WORLD', limit: 8, a: null, b: null,
    init: function () {
      var self = this;
      var sa = $('[data-select="market"]', App.root), sb = $('[data-select="versus"]', App.root);
      if (!sa) return;
      this.code = sa.value; this.versus = sb.value;
      sa.addEventListener('change', function () { self.code = sa.value; self.load(); writeHash(); });
      sb.addEventListener('change', function () { self.versus = sb.value; self.load(); writeHash(); });
      $$('[data-market]', App.root).forEach(function (b) {
        b.addEventListener('click', function () { self.set(b.getAttribute('data-market')); });
      });
      $('[data-market-view]', App.root).addEventListener('click', function (e) {
        var c = e.target.closest('[data-set-market]');
        if (c) self.set(c.getAttribute('data-set-market'));
      });
    },
    set: function (code, versus) {
      if (code && App.meta.marketBy[code]) { this.code = code; $('[data-select="market"]', App.root).value = code; }
      if (versus && (versus === 'WORLD' || App.meta.marketBy[versus])) { this.versus = versus; $('[data-select="versus"]', App.root).value = versus; }
      this.load();
      writeHash();
    },
    load: function () {
      var self = this, view = $('[data-market-view]', App.root);
      if (!view) return;
      var pid = App.period;
      view.classList.add('is-loading');
      var ra = request('market', { period: pid, code: this.code }).then(normaliseMarket);
      var rb = this.versus === 'WORLD' ? Promise.resolve(null) : request('market', { period: pid, code: this.versus }).then(normaliseMarket);
      Promise.all([ra, rb]).then(function (res) {
        if (pid !== App.period) return;
        self.a = res[0]; self.b = res[1];
        view.classList.remove('is-loading');
        self.render();
      }, function (e) {
        view.classList.remove('is-loading');
        $('[data-part="verdict"]', view).innerHTML = '<p class="ww-empty">Could not load this country (' + esc(e.message) + ').</p>';
      });
    },
    // the comparator: another country, or the world (features: all chart entries; counts: the average country)
    versusProfile: function () {
      var p = P();
      if (this.b && !this.b.empty) return { name: marketName(this.versus), short: marketName(this.versus), prof: this.b.profile, world: false };
      var ms = p.profiles.filter(function (r) { return r.country !== 'GLOBAL'; });
      var avg = function (k) { var v = ms.map(function (r) { return r[k]; }).filter(num); return v.reduce(function (a, b) { return a + b; }, 0) / v.length; };
      var d = p.dna, ov = p.overview;
      return {
        name: 'the world', short: 'World', world: true,
        prof: {
          danceability: d.danceability, energy: d.energy, valence: d.valence, acousticness: d.acousticness, speechiness: d.speechiness,
          tempo: d.tempo, explicit: ov.explicit, duration_s: ov.duration_s, major: ov.major,
          tracks: avg('tracks'), number_ones: avg('number_ones'), local_tracks: avg('local_tracks')
        }
      };
    },
    render: function () {
      var view = $('[data-market-view]', App.root), a = this.a;
      var name = marketName(this.code);
      if (!a || a.empty) {
        $('[data-part="verdict"]', view).innerHTML = '<p class="ww-empty">' + esc(name) + ' has no chart in this period. Pick another period or country.</p>';
        ['kpis', 'dna', 'top', 'local'].forEach(function (k) { $('[data-part="' + k + '"]', view).innerHTML = ''; });
        return;
      }
      var pa = a.profile, vs = this.versusProfile(), pb = vs.prof;
      var feats = ['valence', 'danceability', 'energy', 'acousticness', 'speechiness'];
      // the verdict: the biggest relative difference, in plain words
      var best = null;
      feats.forEach(function (k) {
        var diff = pa[k] - pb[k], rel = diff / pb[k];
        if (num(rel) && (!best || Math.abs(diff) > Math.abs(best.diff))) best = { k: k, rel: rel, diff: diff };
      });
      var f = feature(best.k), neutral = Math.abs(best.diff) < 0.015;
      var big = neutral ? esc(name) + ' sounds just like ' + esc(vs.name) + '.' :
        esc(name) + ' sounds ' + Math.round(Math.abs(best.rel) * 100) + '% ' + esc(best.rel > 0 ? f.high : f.low) + ' than ' + esc(vs.name) + '.';
      var maxd = Math.max(8, Math.max.apply(null, feats.map(function (k) { return Math.abs(pa[k] - pb[k]) * 100; })));
      var diffs = feats.map(function (k) {
        var dpts = (pa[k] - pb[k]) * 100, w = Math.abs(dpts) / maxd * 50, ff = feature(k);
        return '<div class="ww-diff"><span>' + esc(ff.label) + '</span><span class="ww-diff-track" style="--c:' + ff.colour + '"><i style="left:' + (dpts < 0 ? 50 - w : 50).toFixed(1) + '%;width:' + w.toFixed(1) + '%"></i><em style="left:' + (50 + (dpts < 0 ? -w : w)).toFixed(1) + '%"></em></span><b>' + (dpts > 0 ? '+' : '') + dpts.toFixed(1) + '</b></div>';
      }).join('');
      $('[data-part="verdict"]', view).innerHTML =
        '<div class="ww-verdict-box' + (neutral ? ' is-neutral' : '') + '">' +
        '<p class="ww-verdict-vs"><b>' + esc(pa.flag || '') + ' ' + esc(name) + '</b> vs <span class="is-vs">' + esc(vs.name) + '</span></p>' +
        '<p class="ww-verdict-big">' + big + '</p>' +
        '<div class="ww-diffs">' + diffs + '</div>' +
        '<p class="ww-diff-scale"><span>\u2190 less than ' + esc(vs.short) + '</span><span>more \u2192</span></p></div>' +
        '<p class="ww-note" style="margin-top:12px">Differences in percentage points of Spotify\u2019s audio scores, averaged over every chart entry. ' + (neutral ? 'No score differs by more than 1.5 points.' : esc(f.label) + ': ' + fmtPct(pa[best.k]) + ' vs ' + fmtPct(pb[best.k]) + '.') + '</p>';
      // key numbers
      var kv = function (label, va, vb, fmt) { return '<div class="ww-kpi"><span>' + label + '</span><b>' + fmt(va) + ' <small>vs ' + fmt(vb) + '</small></b></div>'; };
      var isGlobal = this.code === 'GLOBAL';
      $('[data-part="kpis"]', view).innerHTML = '<div class="ww-kpi-list">' +
        kv('Songs on the chart', pa.tracks, pb.tracks, fmtInt) +
        kv('Songs that reached #1', pa.number_ones, pb.number_ones, fmtInt) +
        (isGlobal ? '' : kv('Songs charting only here', pa.local_tracks, pb.local_tracks, function (v) { return fmtPct(v); })) +
        kv('Explicit entries', pa.explicit, pb.explicit, function (v) { return fmtPct(v); }) +
        kv('Average length', pa.duration_s, pb.duration_s, fmtDur) +
        kv('Average tempo', pa.tempo, pb.tempo, function (v) { return Math.round(v) + ' BPM'; }) +
        '</div><p class="ww-note">' + (vs.world ? 'Counts compare with the average country; shares and scores with all chart entries.' : 'Compared with ' + esc(vs.name) + '\u2019s chart.') + '</p>';
      // paired bars (LS "objective response" bars)
      $('[data-part="dna-title"]', view).textContent = name + ' vs ' + vs.name;
      $('[data-part="dna"]', view).innerHTML =
        '<div class="ww-pair-legend"><span><i style="--c:var(--ww-accent)"></i>' + esc(name) + '</span><span><i style="--c:var(--ww-compare)"></i>' + esc(vs.name) + '</span></div>' +
        '<div class="ww-pair">' + feats.map(function (k) {
          var ff = feature(k);
          return '<div class="ww-pair-row"><span>' + esc(ff.label) + '<small>' + esc(ff.high) + '</small></span><div class="ww-pair-bars">' +
            '<div class="ww-pair-bar"><span class="ww-meter"><i style="width:' + (100 * pa[k]).toFixed(1) + '%;--c:var(--ww-accent)"></i></span><b>' + fmtPct(pa[k]) + '</b></div>' +
            '<div class="ww-pair-bar is-vs"><span class="ww-meter"><i style="width:' + (100 * pb[k]).toFixed(1) + '%;--c:var(--ww-compare)"></i></span><b>' + fmtPct(pb[k]) + '</b></div></div></div>';
        }).join('') + '</div>';
      $('[data-part="top-title"]', view).textContent = 'Top songs in ' + name;
      this.renderTop();
      // local heroes
      var lt = $('[data-part="local-title"]', view), lb = $('[data-part="local"]', view);
      lt.textContent = isGlobal ? 'The Global Top 50' : 'Only in ' + name;
      var ta = a.top_artist;
      var artist = ta ? '<div><p class="ww-label">Top artist</p><p class="ww-artist-big">' + esc(ta.artist) + '</p><p class="ww-tile-text">' + fmtInt(ta.points) + ' chart points from ' + plural(ta.tracks, 'song') + ' on ' + esc(name) + '\u2019s chart.</p></div>' : '<div></div>';
      var only = isGlobal ? '<p class="ww-empty">The Global Top 50 is Spotify\u2019s worldwide chart, so no song is \u201conly here\u201d.</p>' :
        (a.only_here.length ? '<div><p class="ww-label">Biggest songs that charted nowhere else</p><div class="ww-rows is-compact">' + a.only_here.map(function (t, i) {
          return trackRow(t, i + 1, '#' + t.best + '<small>best</small>', null, true);
        }).join('') + '</div></div>' : '<p class="ww-empty">Every song on ' + esc(name) + '\u2019s chart also charted in another country.</p>');
      lb.innerHTML = '<div class="ww-local">' + artist + only + '</div>';
    },
    renderTop: function () {
      var view = $('[data-market-view]', App.root), a = this.a;
      if (!a || a.empty) return;
      var lim = this.limit;
      $('[data-part="top"]', view).innerHTML = a.top.slice(0, lim).map(function (t, i) {
        var v = t.days_at_1 ? t.days_at_1 + '<small>days at #1</small>' : '#' + t.best + '<small>best rank</small>';
        return trackRow(t, i + 1, v, null, true);
      }).join('');
      var more = $('[data-action="more-market"]', view);
      if (more) { more.hidden = a.top.length <= 8; more.querySelector('span').textContent = lim > 8 ? 'Show fewer' : 'Show more'; }
      // the country's number one plays when you reach its list
      var card = $('[data-part="top"]', view), first = a.top[0];
      if (card && first && Player.valid(first.sid)) {
        card.setAttribute('data-autoplay-sid', first.sid); card.setAttribute('data-name', first.name); card.setAttribute('data-artists', first.artists);
        Player.watch(card);
      }
    }
  };

  // ------------------------------------------------------------------ Sound: bubble chart
  function renderScatter() {
    var box = $('[data-chart="scatter"]', App.root);
    if (!box) return;
    var p = P(), xk = segValue('x') || 'danceability', yk = segValue('y') || 'energy';
    var list = p.tracks.filter(function (t) { return t.id <= 80 && num(t[xk]) && num(t[yk]); });
    var sz = sizeOf(box, renderScatter);
    if (!sz) return;
    var W = sz.w || 700, H = sz.h || 520, L = 48, R = 18, T = 16, B = 44;
    var ext = function (k) {
      var v = list.map(function (t) { return t[k]; });
      var lo = Math.min.apply(null, v), hi = Math.max.apply(null, v), pad = (hi - lo) * 0.08 || 0.05;
      if (k !== 'tempo') return [Math.max(0, lo - pad), Math.min(1, hi + pad)];
      return [lo - pad, hi + pad];
    };
    var ex = ext(xk), ey = ext(yk);
    var sx = function (v) { return L + (v - ex[0]) / (ex[1] - ex[0]) * (W - L - R); };
    var sy = function (v) { return T + (1 - (v - ey[0]) / (ey[1] - ey[0])) * (H - T - B); };
    var nm = p.overview.n_markets;
    var rad = function (m) { return 4 + 14 * Math.sqrt(m / nm); };
    var lowC = '#5e5ce6', highC = feature('valence').colour;
    var fmtAxis = function (k, v) { return k === 'tempo' ? Math.round(v) : Math.round(v * 100) + '%'; };
    var svg = box.querySelector('svg');
    var fresh = !svg || box._w !== W || box._h !== H;
    if (fresh) {
      box.innerHTML = '<svg viewBox="0 0 ' + W + ' ' + H + '"><g class="ww-grid"></g><g class="ww-axes"></g><g class="ww-bubbles"></g></svg>';
      svg = box.querySelector('svg');
      box._w = W; box._h = H;
    }
    var grid = '', axes = '';
    for (var i = 0; i <= 4; i++) {
      var vx = ex[0] + (ex[1] - ex[0]) * i / 4, vy = ey[0] + (ey[1] - ey[0]) * i / 4;
      grid += '<line x1="' + sx(vx).toFixed(1) + '" x2="' + sx(vx).toFixed(1) + '" y1="' + T + '" y2="' + (H - B) + '"/>';
      grid += '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + sy(vy).toFixed(1) + '" y2="' + sy(vy).toFixed(1) + '"/>';
      axes += '<text x="' + sx(vx).toFixed(1) + '" y="' + (H - B + 18) + '" text-anchor="middle">' + fmtAxis(xk, vx) + '</text>';
      axes += '<text x="' + (L - 8) + '" y="' + (sy(vy) + 4).toFixed(1) + '" text-anchor="end">' + fmtAxis(yk, vy) + '</text>';
    }
    var fx = feature(xk), fy = feature(yk);
    axes += '<text x="' + (W - R) + '" y="' + (H - 6) + '" text-anchor="end" style="font-weight:600;fill:var(--ww-text)">' + esc(fx.label) + ' \u2192 ' + esc(fx.high) + '</text>';
    axes += '<text x="' + (L + 6) + '" y="' + (T + 12) + '" style="font-weight:600;fill:var(--ww-text)">\u2191 ' + esc(fy.label) + '</text>';
    svg.querySelector('.ww-grid').innerHTML = grid;
    svg.querySelector('.ww-axes').innerHTML = axes;
    var g = svg.querySelector('.ww-bubbles');
    var have = {};
    $$('circle', g).forEach(function (c) { have[c.getAttribute('data-track')] = c; });
    var keep = {};
    list.slice().sort(function (a, b) { return b.markets - a.markets; }).forEach(function (t) {
      var c = have[t.id];
      if (!c) {
        c = document.createElementNS(NS, 'circle');
        c.setAttribute('class', 'ww-bubble');
        c.setAttribute('data-track', t.id);
        c.setAttribute('tabindex', '0');
        c.setAttribute('role', 'button');
        c.setAttribute('cx', 0); c.setAttribute('cy', 0);
        g.appendChild(c);
      }
      keep[t.id] = true;
      c.setAttribute('r', rad(t.markets).toFixed(1));
      c.setAttribute('aria-label', t.name + ' by ' + t.artists);
      c.style.transform = 'translate(' + sx(t[xk]).toFixed(1) + 'px,' + sy(t[yk]).toFixed(1) + 'px)';
      c.style.fill = 'color-mix(in srgb, ' + highC + ' ' + Math.round(100 * clamp(t.valence, 0, 1)) + '%, ' + lowC + ')';
      c.style.fillOpacity = '0.85';
    });
    Object.keys(have).forEach(function (id) { if (!keep[id]) have[id].remove(); });
    if (!box._wired) {
      box._wired = true;
      box.addEventListener('mousemove', function (e) {
        var c = e.target.closest && e.target.closest('.ww-bubble');
        g = box.querySelector('.ww-bubbles');
        if (!c) { g.classList.remove('is-hovering'); Tip.hide(); return; }
        g.classList.add('is-hovering');
        var t = P().byId[+c.getAttribute('data-track')], xk2 = segValue('x'), yk2 = segValue('y');
        Tip.show('<b>' + esc(t.name) + '</b><span>' + esc(t.artists) + '</span>' +
          '<div class="ww-tip-row"><span>' + esc(feature(xk2).label) + '</span><b style="display:inline">' + fmtAxis(xk2, t[xk2]) + '</b></div>' +
          '<div class="ww-tip-row"><span>' + esc(feature(yk2).label) + '</span><b style="display:inline">' + fmtAxis(yk2, t[yk2]) + '</b></div>' +
          '<div class="ww-tip-row"><span>Happiness</span><b style="display:inline">' + fmtPct(t.valence) + '</b></div>' +
          '<div class="ww-tip-row"><span>Countries</span><b style="display:inline">' + t.markets + '</b></div>', e.clientX, e.clientY);
      });
      box.addEventListener('mouseleave', function () { var gg = box.querySelector('.ww-bubbles'); if (gg) gg.classList.remove('is-hovering'); Tip.hide(); });
      box.addEventListener('click', function (e) { var c = e.target.closest && e.target.closest('.ww-bubble'); if (c) Sheet.open(+c.getAttribute('data-track')); });
      box.addEventListener('keydown', function (e) { var c = e.target.closest && e.target.closest('.ww-bubble'); if (c && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); Sheet.open(+c.getAttribute('data-track')); } });
    }
    var lg = $('[data-legend="scatter"]', App.root);
    if (lg) lg.innerHTML = '<span class="is-scale"><i style="background:linear-gradient(90deg,' + lowC + ',' + highC + ')"></i>moodier \u2192 happier</span><span>Bubble size: countries reached (1 to ' + nm + ')</span><span>' + plural(list.length, 'song') + ', the biggest of the period</span>';
  }

  function renderAvgHit() {
    var box = $('[data-part="avg-hit"]', App.root), d = P().dna;
    if (!box) return;
    box.innerHTML = ['danceability', 'energy', 'valence', 'acousticness', 'speechiness'].map(function (k) {
      var f = feature(k);
      return '<div class="ww-feature"><div class="ww-feature-top"><span>' + esc(f.label) + '</span><b>' + fmtPct(d[k]) + '</b></div>' +
        '<span class="ww-meter"><i style="width:' + (100 * d[k]).toFixed(1) + '%;--c:' + f.colour + '"></i></span><p>' + esc(f.help) + '</p></div>';
    }).join('') + '<div class="ww-feature"><div class="ww-feature-top"><span>Tempo</span><b>' + Math.round(d.tempo) + ' BPM</b></div><p>' + esc(feature('tempo').help) + '</p></div>';
  }

  // ------------------------------------------------------------------ Sheet: one song's journey
  var Sheet = {
    last: null,
    isOpen: function () { var s = $('[data-scrim]', App.root); return s && !s.hidden; },
    open: function (id) {
      var self = this, scrim = $('[data-scrim]', App.root), body = $('[data-sheet]', App.root), p = P();
      if (!this.isOpen()) this.last = document.activeElement;
      this.onclose = null;
      Tip.hide();
      body.innerHTML = '<p class="ww-empty">Loading\u2026</p>';
      scrim.hidden = false;
      document.documentElement.style.overflow = 'hidden';
      $('.ww-sheet', scrim).focus();
      request('record', { period: App.period, track: id }).then(function (rec) {
        var t = rec ? rec.track : p.byId[id];
        body.innerHTML = self.html(t, rec ? rec.charts : null, p);
        if (t && Player.valid(t.sid)) Player.auto({ sid: t.sid, name: t.name, artists: t.artists }, 'sheet');   // the song plays when its sheet opens
      }, function () { body.innerHTML = '<p class="ww-empty">Could not load this song.</p>'; });
    },
    // any content in the sheet (the Events lab's form uses it)
    custom: function (html, mount) {
      var scrim = $('[data-scrim]', App.root), body = $('[data-sheet]', App.root);
      if (!this.isOpen()) this.last = document.activeElement;
      this.onclose = null;
      Tip.hide();
      body.innerHTML = html;
      scrim.hidden = false;
      document.documentElement.style.overflow = 'hidden';
      $('.ww-sheet', scrim).scrollTop = 0;
      $('.ww-sheet', scrim).focus({ preventScroll: true });
      if (mount) mount(body);
    },
    close: function () {
      var scrim = $('[data-scrim]', App.root);
      if (!scrim || scrim.hidden) return;
      scrim.hidden = true;
      document.documentElement.style.overflow = '';
      if (this.onclose) { var f = this.onclose; this.onclose = null; f(); }
      Player.leave('sheet');
      if (this.last && this.last.focus) this.last.focus({ preventScroll: true });
    },
    html: function (t, charts, p) {
      if (!t) return '<p class="ww-empty">This song is not in the data of this period.</p>';
      var ch = {};
      if (charts) String(charts).split('|').forEach(function (s) { var q = s.split(':'); if (q[0]) ch[q[0]] = { best: +q[1], entries: +q[2], days1: +q[3] }; });
      var nm = p.overview.n_markets;
      var head = '<div class="ww-sheet-head">' + coverHtml(t, 'lg') + '<div><p class="ww-label">Song \u00b7 ' + esc(p.period.label) + '</p><h2 id="ww-sheet-title">' + esc(t.name) + '</h2><p>' + esc(t.artists) +
        (t.album ? ' \u00b7 ' + esc(t.album) : '') + (t.year ? ' \u00b7 first released ' + t.year : '') + (t.explicit ? ' \u00b7 explicit' : '') + '</p>' +
        (Player.valid(t.sid) ? '<p class="ww-sheet-play">' + playBtn(t, 'md') + '</p>' : '') + '</div></div>';
      var stats = '<div class="ww-sheet-stats">' +
        '<div><b>' + t.markets + '</b><span>of ' + nm + ' countries reached</span></div>' +
        '<div><b>#' + t.best + '</b><span>best rank' + (t.n1 ? ', #1 in ' + plural(t.n1, 'country', 'countries') : '') + '</span></div>' +
        '<div><b>' + fmtK(t.points) + '</b><span>chart points</span></div>' +
        '<div><b>' + fmtDur(t.dur) + '</b><span>' + Math.round(t.tempo || 0) + ' BPM \u00b7 ' + fmtPct(t.valence) + ' happy</span></div></div>';
      if (!charts) return head + stats + '<p class="ww-sheet-note">The country-by-country history of this song is not embedded in this file. The Shiny app has every song\u2019s.</p>';
      var regions = {};
      App.meta.markets.forEach(function (m) { if (m.code !== 'GLOBAL') (regions[m.region] = regions[m.region] || []).push(m); });
      var col = function (best) { return best === 1 ? 'var(--ww-accent)' : best <= 10 ? 'color-mix(in srgb, var(--ww-accent) 70%, var(--ww-bg-3))' : 'color-mix(in srgb, var(--ww-accent) 38%, var(--ww-bg-3))'; };
      var map = '<p class="ww-label">Where it charted</p><div class="ww-sheet-map">' + App.meta.regions.filter(function (r) { return regions[r]; }).map(function (r) {
        return '<div class="ww-sheet-region"><span>' + esc(r) + '</span><div>' + regions[r].map(function (m) {
          var c = ch[m.code];
          var title = m.name + (c ? ': best #' + c.best + ', ' + plural(c.entries, 'day') + ' on the chart' + (c.days1 ? ', ' + c.days1 + ' at #1' : '') : ': not on the chart');
          return '<span class="ww-sdot' + (c ? '' : ' is-off') + '" style="--c:' + (c ? col(c.best) : 'transparent') + '" title="' + esc(title) + '">' + m.code + '</span>';
        }).join('') + '</div></div>';
      }).join('') + '</div>';
      var legend = '<div class="ww-legend is-inline"><span><i style="--c:var(--ww-accent)"></i>#1</span><span><i style="--c:color-mix(in srgb, var(--ww-accent) 70%, var(--ww-bg-3))"></i>Top 10</span><span><i style="--c:color-mix(in srgb, var(--ww-accent) 38%, var(--ww-bg-3))"></i>Top 50</span><span><i style="--c:transparent;box-shadow:inset 0 0 0 1.5px var(--ww-line-2)"></i>Not on the chart</span></div>';
      var g = ch.GLOBAL ? '<p class="ww-sheet-note">Global Top 50: best #' + ch.GLOBAL.best + ', ' + plural(ch.GLOBAL.entries, 'day') + ' on the chart' + (ch.GLOBAL.days1 ? ', ' + ch.GLOBAL.days1 + ' at #1' : '') + '.</p>' : '';
      var topM = Object.keys(ch).filter(function (c) { return c !== 'GLOBAL'; }).sort(function (a, b) { return ch[b].entries - ch[a].entries; }).slice(0, 3);
      var longest = topM.length ? '<p class="ww-sheet-note">Longest runs: ' + topM.map(function (c) { return marketName(c) + ' (' + plural(ch[c].entries, 'day') + ')'; }).join(', ') + '. Hover a dot for details.</p>' : '';
      return head + stats + map + legend + g + longest;
    },
    init: function () {
      var self = this, scrim = $('[data-scrim]', App.root);
      if (!scrim) return;
      scrim.addEventListener('click', function (e) { if (e.target === scrim) self.close(); });
      document.addEventListener('keydown', function (e) {
        if (!self.isOpen()) return;
        if (e.key === 'Escape') { e.preventDefault(); self.close(); }
        if (e.key === 'Tab') { // keep focus inside the sheet
          var f = $$('button:not([hidden]), a[href], input:not([hidden]), select, textarea, [tabindex="0"]', $('.ww-sheet', scrim));
          if (!f.length) return;
          if (e.shiftKey && document.activeElement === f[0]) { e.preventDefault(); f[f.length - 1].focus(); }
          else if (!e.shiftKey && document.activeElement === f[f.length - 1]) { e.preventDefault(); f[0].focus(); }
        }
      });
    }
  };

  // ------------------------------------------------------------------ previews and sound
  // A song's 30-second preview plays in the dock: from the stored preview address (an <audio> element:
  // instant, with progress, mute and autoplay), else through Spotify's embedded player (loaded on the
  // first use; the visitor presses play inside it). Autoplay: the story deck plays the song of each
  // card while it is on screen, and a few places (the top song at a glance, a country's number one,
  // your own top song) play theirs when you reach them. Browsers only let sound start after the visitor
  // has clicked or pressed a key on the page: until then the sound buttons pulse ("tap for sound").
  // The choice to mute is remembered. No sound in capture mode (screenshots).
  var Player = {
    sid: null, cur: null, mode: null, audio: null, playing: false, muted: false, unlocked: false, pending: null,
    zone: null, closedAt: 0, ctrl: null, apiP: null, el: null, fadeT: null,
    valid: function (sid) { return /^[0-9A-Za-z]{22}$/.test(String(sid || '')); },
    previewOf: function (sid) { var m = App.media && App.media.previews; return (m && m[sid]) || null; },
    init: function () {
      var self = this;
      this.el = $('[data-player]', App.root);
      try { this.muted = localStorage.getItem('ww-sound') === 'off'; } catch (e) { this.muted = false; }
      var unlock = function () {
        if (self.unlocked) return;
        self.unlocked = true;
        App.root.classList.remove('is-sound-locked');
        if (self.pending && !self.muted) { var t = self.pending; self.pending = null; self.start(t, self.zone); }
      };
      ['pointerdown', 'keydown', 'touchstart'].forEach(function (ev) { document.addEventListener(ev, unlock, { capture: true, passive: true }); });
      this.markSound();
      if (!this.el) return;
      var bar = $('[data-player-bar]', this.el);
      if (bar) bar.addEventListener('click', function (e) {
        if (!self.audio || !self.audio.duration) return;
        var r = bar.getBoundingClientRect();
        self.audio.currentTime = clamp((e.clientX - r.left) / r.width, 0, 1) * self.audio.duration;
      });
    },
    ensureAudio: function () {
      if (this.audio) return this.audio;
      var self = this, a = document.createElement('audio');
      a.preload = 'auto';
      a.addEventListener('play', function () { self.playing = true; self.mark(); });
      a.addEventListener('pause', function () { self.playing = false; self.mark(); });
      a.addEventListener('ended', function () { self.playing = false; self.mark(); });
      a.addEventListener('timeupdate', function () {
        var p = $('[data-player-bar] i', self.el);
        if (p && a.duration) p.style.transform = 'scaleX(' + (a.currentTime / a.duration).toFixed(4) + ')';
      });
      a.addEventListener('error', function () { if (self.cur) { var t = self.cur; self.cur = null; self.embed(t); } });
      this.audio = a;
      return a;
    },
    // every play button, the dock and the sound switches show the current state
    mark: function () {
      var self = this;
      $$('[data-action="preview"]', App.root).forEach(function (b) {
        var on = b.getAttribute('data-sid') === self.sid;
        b.classList.toggle('is-current', on);
        b.classList.toggle('is-playing', on && self.playing);
        var ic = $('.ww-play-icon', b);
        if (ic) ic.innerHTML = icon(on && self.playing ? 'pause' : 'play', b.classList.contains('is-lg') ? 28 : 14);
        b.setAttribute('aria-pressed', on && self.playing ? 'true' : 'false');
      });
      if (this.el) {
        this.el.classList.toggle('is-playing', this.playing);
        var pp = $('[data-action="player-toggle"]', this.el);
        if (pp) { pp.innerHTML = icon(this.playing ? 'pause' : 'play', 16); pp.setAttribute('aria-label', this.playing ? 'Pause' : 'Play'); }
      }
      App.root.classList.toggle('is-music', this.playing);
    },
    markSound: function () {
      var m = this.muted;
      $$('[data-action="sound-toggle"]', App.root).forEach(function (b) {
        b.innerHTML = icon(m ? 'mute' : 'sound', 16);
        b.setAttribute('aria-pressed', m ? 'true' : 'false');
        b.setAttribute('aria-label', m ? 'Sound off: turn the previews on' : 'Sound on: mute the previews');
        b.title = b.getAttribute('aria-label');
        b.classList.toggle('is-muted', m);
      });
      App.root.classList.toggle('is-sound-off', m);
    },
    fade: function (to, ms, done) {
      var a = this.audio, self = this;
      clearInterval(this.fadeT);
      if (!a) { if (done) done(); return; }
      var from = a.volume, steps = Math.max(1, Math.round(ms / 40)), k = 0;
      this.fadeT = setInterval(function () {
        k++;
        a.volume = clamp(from + (to - from) * k / steps, 0, 1);
        if (k >= steps) { clearInterval(self.fadeT); if (done) done(); }
      }, 40);
    },
    show: function (t) {
      if (!this.el) return;
      this.el.hidden = false;
      var cover = coverHtml({ name: t.name, artists: t.artists, sid: t.sid, cover: (String(t.name).length + String(t.artists || '').length) % 8 }, 'sm');
      $('[data-player-title]', this.el).innerHTML = cover + '<span><b>' + esc(t.name || 'Preview') + '</b>' + (t.artists ? '<span>' + esc(t.artists) + '</span>' : '') + '</span>';
      this.el.classList.toggle('is-embed', this.mode === 'embed');
    },
    // start a song (audio when its preview address is known, else Spotify's player)
    start: function (t, zone) {
      var pv = this.previewOf(t.sid) || t.pv;
      this.zone = zone || null;
      if (!pv) { if (!zone) this.embed(t); return; }
      var self = this, a = this.ensureAudio();
      this.mode = 'audio'; this.sid = t.sid; this.cur = t;
      this.show(t);
      var go = function () {
        a.src = pv; a.currentTime = 0; a.volume = 0;
        var pr = a.play();
        if (pr && pr.then) pr.then(function () { self.fade(1, 450); }, function () { self.pending = t; App.root.classList.add('is-sound-locked'); self.mark(); });
        else self.fade(1, 450);
      };
      if (this.playing) this.fade(0, 220, go); else go();
      this.mark();
    },
    // a click on a play button: play, or pause the song that is playing
    open: function (t) {
      if (!this.valid(t.sid)) return;
      this.unlocked = true;
      if (this.sid === t.sid) {
        if (this.mode === 'audio' && this.audio) { if (this.audio.paused) { this.audio.play(); this.fade(1, 200); } else this.audio.pause(); return; }
        if (this.mode === 'embed' && this.ctrl) { this.ctrl.togglePlay(); return; }
      }
      if (this.muted) { this.muted = false; this.persist(); this.markSound(); }
      if (Story && Story.setPaused && !this.previewOf(t.sid)) Story.setPaused(true);   // Spotify's player needs a press: the deck waits
      this.start(t, null);
    },
    // the next song is fetched ahead, so it starts at once (the browser keeps it in its cache)
    prefetch: function (sid) {
      var pv = this.previewOf(sid);
      if (!pv || App.capture || this.muted) return;
      if (!this.pre) { this.pre = document.createElement('audio'); this.pre.preload = 'auto'; this.pre.muted = true; }
      if (this.pre.getAttribute('src') !== pv) { this.pre.src = pv; try { this.pre.load(); } catch (e) { /* ignore */ } }
    },
    // autoplay requests from the deck and the places that play their song when you reach them
    auto: function (t, zone) {
      if (t && this.valid(t.sid) && !this.previewOf(t.sid) && this.unlocked && !App.capture) this.loadApi();   // warm Spotify's player for a click
      if (App.capture || !t || !this.valid(t.sid) || !this.previewOf(t.sid)) return;
      if (Date.now() - this.closedAt < 60000) return;                 // closed a minute ago: stay quiet
      if (this.zone === zone && this.sid === t.sid && this.playing) return;
      if (this.muted) { this.zone = zone; return; }
      if (!this.unlocked) { this.pending = t; this.zone = zone; App.root.classList.add('is-sound-locked'); this.show(t); this.mark(); return; }
      this.start(t, zone);
    },
    leave: function (zone) {
      if (this.zone !== zone) return;
      this.pending = null;
      if (this.mode === 'audio' && this.playing) { var a = this.audio; this.fade(0, 500, function () { a.pause(); }); }
      this.zone = null;
    },
    persist: function () { try { localStorage.setItem('ww-sound', this.muted ? 'off' : 'on'); } catch (e) { /* storage may be blocked */ } },
    toggleSound: function () {
      this.muted = !this.muted;
      this.unlocked = true;
      this.persist();
      this.markSound();
      if (this.muted) { if (this.mode === 'audio' && this.playing) { var a = this.audio; this.fade(0, 250, function () { a.pause(); }); } if (this.ctrl) { try { this.ctrl.pause(); } catch (e) { /* gone */ } } }
      else if (this.pending) { var t = this.pending; this.pending = null; this.start(t, this.zone); }
      else if (this.cur && this.mode === 'audio' && this.audio && this.audio.paused) { this.audio.play(); this.fade(1, 300); }
      toast(this.muted ? 'Previews muted' : 'Previews on');
    },
    toggle: function () {
      if (this.mode === 'audio' && this.audio) { if (this.audio.paused) { this.audio.play(); this.fade(1, 200); } else this.audio.pause(); }
      else if (this.ctrl) this.ctrl.togglePlay();
    },
    // Spotify's embedded player, for songs without a stored preview address
    loadApi: function () {
      if (this.apiP) return this.apiP;
      this.apiP = new Promise(function (resolve, reject) {
        if (window.WWSpotifyApi) { resolve(window.WWSpotifyApi); return; }
        var prev = window.onSpotifyIframeApiReady;
        window.onSpotifyIframeApiReady = function (api) {
          window.WWSpotifyApi = api;
          if (typeof prev === 'function') { try { prev(api); } catch (e) { /* someone else's handler */ } }
          resolve(api);
        };
        var sc = document.createElement('script');
        sc.async = true;
        sc.src = 'https://open.spotify.com/embed/iframe-api/v1';
        sc.onerror = function () { reject(new Error('offline')); };
        document.head.appendChild(sc);
        setTimeout(function () { reject(new Error('timeout')); }, 6000);
      });
      this.apiP.catch(function () { /* the plain embed takes over */ });
      return this.apiP;
    },
    embed: function (t) {
      var self = this;
      if (this.audio && !this.audio.paused) this.audio.pause();
      this.mode = 'embed'; this.sid = t.sid; this.cur = t; this.playing = false;
      this.show(t); this.mark();
      var host = $('[data-player-embed]', this.el), uri = 'spotify:track:' + t.sid;
      this.loadApi().then(function (api) {
        if (self.ctrl) { self.ctrl.loadUri(uri); self.ctrl.play(); return; }
        host.innerHTML = '<div></div>';
        api.createController(host.firstChild, { uri: uri, width: '100%', height: 80 }, function (c) {
          self.ctrl = c;
          c.addListener('ready', function () { try { c.play(); } catch (e) { /* the visitor presses play */ } });
          c.addListener('playback_update', function (ev) {
            var d = ev && ev.data ? ev.data : {}, now = !d.isPaused && !d.isBuffering;
            if (self.mode === 'embed' && now !== self.playing) { self.playing = now; self.mark(); }
          });
        });
      }, function () {
        host.innerHTML = '<iframe title="Spotify preview" src="https://open.spotify.com/embed/track/' + t.sid + '?utm_source=generator&amp;theme=0" width="100%" height="80" frameborder="0" allow="autoplay; clipboard-write; encrypted-media; fullscreen; picture-in-picture" loading="lazy"></iframe>';
      });
    },
    close: function () {
      if (this.audio) this.audio.pause();
      if (this.ctrl) { try { this.ctrl.pause(); } catch (e) { /* gone */ } }
      this.playing = false; this.sid = null; this.cur = null; this.pending = null; this.zone = null;
      this.closedAt = Date.now();
      App.root.classList.remove('is-sound-locked');
      if (this.el) this.el.hidden = true;
      this.mark();
    },
    // places that play their song when they come into view (most of them at least 60% visible)
    watch: function (el) {
      if (!el || el._wwWatched || !('IntersectionObserver' in window)) return;
      el._wwWatched = true;
      var self = this;
      if (!this.io) {
        this.io = new IntersectionObserver(function (entries) {
          entries.forEach(function (en) {
            var z = en.target;
            clearTimeout(z._wwT);
            if (en.isIntersecting) {
              z._wwT = setTimeout(function () {
                var sid = z.getAttribute('data-autoplay-sid');
                if (sid) self.auto({ sid: sid, name: z.getAttribute('data-name'), artists: z.getAttribute('data-artists') }, z);
              }, 700);
            } else self.leave(z);
          });
        }, { threshold: 0.6 });
      }
      this.io.observe(el);
    }
  };

  // ------------------------------------------------------------------ the country-day panel (Events lab, Explore)
  // Decoded once, on first use: embedded in the HTML file, sent by the server in Shiny.
  var panelP = null;
  function panel() {
    if (panelP) return panelP;
    panelP = new Promise(function (resolve, reject) {
      var node = document.getElementById('ww-panel');
      if (node) setTimeout(function () { try { resolve(window.WWEngine.decodePanel(JSON.parse(node.textContent))); } catch (e) { reject(e); } }, 0);
      else request('panel', {}).then(function (enc) { resolve(window.WWEngine.decodePanel(enc)); }, reject);
    });
    panelP.catch(function () { panelP = null; });
    return panelP;
  }

  // ------------------------------------------------------------------ plugin API (www/js/events.js, explore.js)
  var API = {
    panel: panel,
    App: App, P: P, $: $, $$: $$, esc: esc, clamp: clamp, num: num, debounce: debounce, rows: rows,
    fmtInt: fmtInt, fmtPct: fmtPct, fmtK: fmtK, fmtDate: fmtDate, parseDate: parseDate, plural: plural, MONTHS: MONTHS,
    coverHtml: coverHtml, trackRow: trackRow, playBtn: playBtn, Player: Player, marketName: marketName, request: request, toast: toast, Tip: Tip,
    Sheet: Sheet, Lazy: Lazy, sizeOf: sizeOf, segValue: segValue, setSeg: setSeg, writeHash: function () { writeHash(); },
    readHash: readHash, scrollToEl: scrollToEl
  };

  // ------------------------------------------------------------------ boot
  function boot(root) {
    if (root.getAttribute('data-ready')) return;
    var node = document.getElementById('ww-data');
    if (!node) return;
    App.root = root;
    App.booting = true;
    App.mode = root.getAttribute('data-mode') || 'html';
    App.capture = root.hasAttribute('data-capture') || /[?&]capture/.test(location.search);
    App.data = normalise(JSON.parse(node.textContent));
    App.media = App.data.media || { covers: {}, previews: {} };
    App.meta = App.data.meta;
    App.transport = App.mode === 'shiny' && window.Shiny ? new ShinyTransport(root) : new LocalTransport(App.data);
    var h = readHash();
    initSegs();
    initChrome();
    initSearch();
    Story.init();
    Journey.init();
    Markets.init();
    Sheet.init();
    Player.init();
    hydrate(root);
    initEffects();
    Lazy.register('overview', function () { renderOverview(); renderDominators(false); });
    Lazy.register('journey', function () { Journey.build(); });
    Lazy.register('trends', function () { renderMood(); renderArtists(); renderMomentum(); });
    Lazy.register('markets', function () { Markets.load(); });
    Lazy.register('sound', function () { renderScatter(); renderAvgHit(); });
    (window.WWModules || []).forEach(function (m) { try { m.init(API); } catch (e) { if (window.console) console.error('WorldWrapped module:', e); } });
    if (h.m || h.v) { if (h.m && App.meta.marketBy[h.m]) { Markets.code = h.m; $('[data-select="market"]', root).value = h.m; } if (h.v && (h.v === 'WORLD' || App.meta.marketBy[h.v])) { Markets.versus = h.v; $('[data-select="versus"]', root).value = h.v; } }
    Lazy.init();
    setPeriod(h.p && App.data.periods[h.p] ? h.p : App.meta.default_period, { initial: true });
    // hero numbers count up once on load
    $$('.ww-hero .ww-count', root).forEach(function (el) { countUp(el); });
    // print: every chapter drawn, every counter on its true value (LUM-P-02)
    window.addEventListener('beforeprint', function () { Lazy.flush(); $$('.ww-count', root).forEach(function (el) { countUp(el, true); }); });
    root.setAttribute('data-ready', '1');
    App.booting = false;
    if (window.performance && performance.mark) performance.mark('ww-ready');
    window.WW = { app: App, rows: rows, setPeriod: setPeriod, story: Story, markets: Markets, sheet: Sheet, lazy: Lazy, api: API, player: Player };
  }

  function start() { $$('.ww[data-mode]').forEach(boot); }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
})();
