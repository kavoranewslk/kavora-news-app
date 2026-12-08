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

  function mark() { document.documentElement.classList.add("kavora-app"); }
  if (document.documentElement) mark(); else document.addEventListener("DOMContentLoaded", mark);
})();
