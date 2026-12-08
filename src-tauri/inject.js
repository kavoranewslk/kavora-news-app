// Injected into every page the app shows (including the live website).
// Keeps navigation inside kavoranewslk.github.io and sends every other link to the system browser.
(function () {
  if (window.__kavoraApp) return;
  window.__kavoraApp = true;
  var APP_HOSTS = ["kavoranewslk.github.io", "tauri.localhost", "localhost"];
  var OPEN = "https://kavoranewslk.github.io/__kavora_open__?u=";
  var EXT_SCHEMES = ["mailto:", "tel:", "sms:", "whatsapp:", "viber:", "intent:", "market:", "fb:", "tg:"];

  function isApp(u) { return (u.protocol === "http:" || u.protocol === "https:") && APP_HOSTS.indexOf(u.hostname) !== -1; }
  function external(u) { return EXT_SCHEMES.indexOf(u.protocol) !== -1 || ((u.protocol === "http:" || u.protocol === "https:") && !isApp(u)); }
  function openExternal(href) { window.location.href = OPEN + encodeURIComponent(href); }

  document.addEventListener("click", function (e) {
    if (e.defaultPrevented || e.button > 1) return;
    var a = e.target && e.target.closest ? e.target.closest("a[href]") : null;
    if (!a || a.hasAttribute("download")) return;
    var u; try { u = new URL(a.getAttribute("href"), location.href); } catch (_) { return; }
    if (external(u)) { e.preventDefault(); e.stopImmediatePropagation(); openExternal(u.href); }
    else if (a.target === "_blank" || e.button === 1 || e.ctrlKey || e.metaKey || e.shiftKey) { e.preventDefault(); location.href = u.href; }
  }, true);

  var nativeOpen = window.open;
  window.open = function (url) {
    if (!url) return nativeOpen.apply(window, arguments);
    try {
      var u = new URL(url, location.href);
      if (external(u)) { openExternal(u.href); return null; }
      location.href = u.href; return window;
    } catch (_) { return null; }
  };

  // Desktop shortcuts: F5 / Ctrl+R reload, Alt+Left/Right history, mouse back/forward buttons
  document.addEventListener("keydown", function (e) {
    if (e.key === "F5" || ((e.ctrlKey || e.metaKey) && (e.key === "r" || e.key === "R"))) { e.preventDefault(); location.reload(); }
    else if (e.altKey && e.key === "ArrowLeft") { e.preventDefault(); history.back(); }
    else if (e.altKey && e.key === "ArrowRight") { e.preventDefault(); history.forward(); }
  });
  document.addEventListener("mouseup", function (e) {
    if (e.button === 3) { e.preventDefault(); history.back(); }
    else if (e.button === 4) { e.preventDefault(); history.forward(); }
  });

  // ---------------------------------------------------------------- window.KavoraApp bridge
  // Android: native object window.KavoraNative (addJavascriptInterface).
  // Desktop: Tauri commands (allowed for this site only, see capabilities/remote.json).
  var subs = {};
  window.__kavoraEmit = function (ev, data) {
    (subs[ev] || []).slice().forEach(function (f) { try { f(data); } catch (_) {} });
  };
  function on(ev, cb) {
    (subs[ev] = subs[ev] || []).push(cb);
    return function () { subs[ev] = (subs[ev] || []).filter(function (f) { return f !== cb; }); };
  }
  function parse(s, d) { try { return JSON.parse(s); } catch (_) { return d; } }
  var bridge = null;
  function build() {
  if (bridge) return;
  var N = window.KavoraNative;
  var T = window.__TAURI_INTERNALS__;
  if (N && typeof N.info === "function") {
    var info = parse(N.info(), {});
    bridge = {
      platform: "android",
      version: info.version || "0",
      features: info.features || ["share", "notify", "widget", "haptic"],
      getPrefs: function () { return Promise.resolve(parse(N.getPrefs(), {})); },
      setPrefs: function (p) { return Promise.resolve(parse(N.setPrefs(JSON.stringify(p || {})), {})); },
      share: function (d) { try { return Promise.resolve(!!N.share(d.title || "", d.url || "", d.text || "")); } catch (_) { return Promise.resolve(false); } },
      testNotification: function () { N.testNotification(); },
      pinWidget: function () { try { return Promise.resolve(!!N.pinWidget()); } catch (_) { return Promise.resolve(false); } },
      haptic: function () { try { N.haptic(); } catch (_) {} },
      setLang: function (l) { try { N.setLang(String(l)); } catch (_) {} },
      on: on
    };
  } else if (T && typeof T.invoke === "function") {
    var ua = navigator.userAgent;
    var inv = function (cmd, args) { return T.invoke(cmd, args || {}); };
    bridge = {
      platform: /Windows/.test(ua) ? "windows" : /Mac OS X/.test(ua) ? "macos" : "linux",
      version: window.__KAVORA_VER__ || "0",
      features: ["notify", "update"],
      getPrefs: function () { return inv("kv_get_prefs"); },
      setPrefs: function (p) { return inv("kv_set_prefs", { patch: p || {} }).then(function (r) { window.__kavoraEmit("prefs", r); return r; }); },
      share: function () { return Promise.resolve(false); },
      testNotification: function () { inv("kv_test_notification").catch(function () {}); },
      checkUpdates: function () { inv("kv_check_updates").catch(function () {}); },
      setLang: function (l) { inv("kv_set_lang", { lang: String(l) }).catch(function () {}); },
      on: on
    };
  }
  if (bridge) {
    try { Object.defineProperty(window, "KavoraApp", { value: bridge, configurable: false, writable: false }); }
    catch (_) { window.KavoraApp = bridge; }
    if (document.documentElement) mark();
  }
  }
  build();
  if (!bridge) document.addEventListener("DOMContentLoaded", build);

  function mark() {
    var c = document.documentElement.classList;
    c.add("kavora-app");
    if (bridge) c.add("kavora-" + bridge.platform);
  }
  if (document.documentElement) mark(); else document.addEventListener("DOMContentLoaded", mark);
})();
