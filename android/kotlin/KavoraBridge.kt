package __PKG__

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Build
import android.view.HapticFeedbackConstants
import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.core.app.ActivityCompat
import org.json.JSONArray
import org.json.JSONObject

/** window.KavoraNative — called by inject.js, which wraps it as window.KavoraApp. */
class KavoraBridge(private val act: MainActivity, private val web: WebView) {
  private val ctx = act.applicationContext

  companion object { const val REQ_NOTIFY = 7301 }

  private fun emit(ev: String, json: String) {
    act.runOnUiThread { web.evaluateJavascript("window.__kavoraEmit&&window.__kavoraEmit('$ev',$json)", null) }
  }

  fun onPermissionResult(granted: Boolean) {
    if (!granted) KavoraNews.prefs(ctx).edit().putBoolean("asked", true).apply()
    emit("prefs", KavoraNews.prefsJson(ctx))
  }

  private fun askPermission(): Boolean {
    if (Build.VERSION.SDK_INT < 33 || KavoraNews.permitted(ctx)) return false
    KavoraNews.prefs(ctx).edit().putBoolean("asked", true).apply()
    act.runOnUiThread {
      ActivityCompat.requestPermissions(act, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFY)
    }
    return true
  }

  @JavascriptInterface
  fun info(): String = JSONObject()
    .put("version", KavoraNews.version(ctx))
    .put("features", JSONArray(listOf("share", "notify", "widget", "haptic")))
    .toString()

  @JavascriptInterface
  fun getPrefs(): String = KavoraNews.prefsJson(ctx)

  @JavascriptInterface
  fun setPrefs(json: String): String {
    val o = try { JSONObject(json) } catch (e: Exception) { JSONObject() }
    val e = KavoraNews.prefs(ctx).edit()
    if (o.has("notifyLang")) {
      val l = o.optString("notifyLang")
      if (l == "all" || l == "si" || l == "en") e.putString("notifyLang", l)
    }
    var turnedOn = false
    if (o.has("notify")) {
      turnedOn = o.optBoolean("notify")
      e.putBoolean("notify", turnedOn)
    }
    e.apply()
    if (turnedOn) {
      askPermission()
      KavoraNews.schedule(ctx)
    }
    return KavoraNews.prefsJson(ctx)
  }

  @JavascriptInterface
  fun share(title: String, url: String, text: String): Boolean {
    val body = listOf(title, text, url).filter { it.isNotBlank() }.distinct().joinToString("\n")
    val send = Intent(Intent.ACTION_SEND).apply {
      type = "text/plain"
      putExtra(Intent.EXTRA_SUBJECT, title)
      putExtra(Intent.EXTRA_TITLE, title)
      putExtra(Intent.EXTRA_TEXT, body)
    }
    act.runOnUiThread {
      try { act.startActivity(Intent.createChooser(send, if (title.isBlank()) "Kavora News" else title)) } catch (_: Exception) {}
    }
    return true
  }

  @JavascriptInterface
  fun testNotification() {
    if (askPermission()) return
    val si = KavoraNews.prefs(ctx).getString("lang", "si") != "en"
    val o = JSONObject()
      .put("id", 999_999)
      .put("title", if (si) "Kavora News — පරීක්ෂණ දැනුම්දීමක්" else "Kavora News — test notification")
      .put("body", if (si) "දැනුම්දීම් නිවැරදිව ක්‍රියා කරයි ✓" else "Notifications are working ✓")
      .put("url", "/")
    Thread { KavoraNews.notify(ctx, o) }.start()
  }

  @JavascriptInterface
  fun pinWidget(): Boolean {
    if (Build.VERSION.SDK_INT < 26) return false
    val m = AppWidgetManager.getInstance(ctx)
    if (!m.isRequestPinAppWidgetSupported) return false
    return try { m.requestPinAppWidget(ComponentName(ctx, HeadlinesWidget::class.java), null, null) } catch (_: Exception) { false }
  }

  @JavascriptInterface
  fun haptic() {
    act.runOnUiThread { web.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY) }
  }

  @JavascriptInterface
  fun setLang(lang: String) {
    if (lang != "si" && lang != "en") return
    val p = KavoraNews.prefs(ctx)
    if (p.getString("lang", "") == lang) return
    p.edit().putString("lang", lang).apply()
    Thread { KavoraNews.refreshWidgets(ctx, true) }.start()
  }

  @JavascriptInterface
  fun pendingUrl(): String {
    val u = KavoraNews.pendingUrl ?: ""
    KavoraNews.pendingUrl = null
    return u
  }
}
