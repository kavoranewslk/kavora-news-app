package __PKG__

import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.WebView
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

class MainActivity : TauriActivity() {
  private var web: WebView? = null
  private var bridge: KavoraBridge? = null
  private val main = Handler(Looper.getMainLooper())
  private var inForeground = false

  /** While the app is open, check for breaking news every 3 minutes (shown as an in-app banner). */
  private val foregroundPoll = object : Runnable {
    override fun run() {
      if (!inForeground) return
      val ctx = applicationContext
      Thread { KavoraNews.poll(ctx) }.start()
      main.postDelayed(this, 180_000L)
    }
  }

  // We handle Back ourselves: close open layers on the page first, never go back to the splash.
  override val handleBackNavigation: Boolean = false

  override fun onCreate(savedInstanceState: Bundle?) {
    val navy = Color.parseColor("#0B1F3A")
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(navy),
      navigationBarStyle = SystemBarStyle.dark(navy)
    )
    KavoraNews.pendingUrl = KavoraNews.urlFromIntent(intent)
    super.onCreate(savedInstanceState)
    val root = findViewById<View>(android.R.id.content)
    root.setBackgroundColor(navy)
    ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
      val bars = insets.getInsets(
        WindowInsetsCompat.Type.systemBars() or
        WindowInsetsCompat.Type.displayCutout() or
        WindowInsetsCompat.Type.ime()
      )
      v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
      WindowInsetsCompat.CONSUMED
    }
    KavoraNews.ensureChannel(this)
    KavoraNews.schedule(this)
    onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
      override fun handleOnBackPressed() { goBack() }
    })
  }

  private fun goBack() {
    val w = web
    if (w == null) { moveTaskToBack(true); return }
    w.evaluateJavascript("(window.__kavoraBack&&window.__kavoraBack())?1:0") { r ->
      if (r == "1") return@evaluateJavascript
      val list = w.copyBackForwardList()
      val i = list.currentIndex
      val prev = if (i > 0) list.getItemAtIndex(i - 1)?.url else null
      if (prev != null && !prev.contains("tauri.localhost") && !prev.startsWith("file:")) w.goBack()
      else moveTaskToBack(true)
    }
  }

  override fun onWebViewCreate(webView: WebView) {
    super.onWebViewCreate(webView)
    web = webView
    val b = KavoraBridge(this, webView)
    bridge = b
    webView.addJavascriptInterface(b, "KavoraNative")
    KavoraNews.listener = { json ->
      main.post { webView.evaluateJavascript("window.__kavoraEmit&&window.__kavoraEmit('notification',$json)", null) }
    }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    val u = KavoraNews.urlFromIntent(intent) ?: return
    web?.loadUrl(u)
  }

  @Deprecated("Deprecated in Java")
  override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode == KavoraBridge.REQ_NOTIFY) {
      val ok = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
      bridge?.onPermissionResult(ok)
    }
  }

  override fun onResume() {
    super.onResume()
    inForeground = true
    KavoraNews.foreground = true
    main.removeCallbacks(foregroundPoll)
    main.postDelayed(foregroundPoll, 5_000L)
  }

  override fun onPause() {
    super.onPause()
    inForeground = false
    KavoraNews.foreground = false
    main.removeCallbacks(foregroundPoll)
  }
}
