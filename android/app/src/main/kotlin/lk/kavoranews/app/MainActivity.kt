package lk.kavoranews.app

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Flutter host. Native features are exposed on the `lk.kavoranews.app/native` channel:
 * breaking-news alerts (WorkManager + notifications), the headlines widget and APK self-update.
 * Deep links (App Links, kavoranews://, notification/widget taps) are delivered by app_links.
 */
class MainActivity : FlutterActivity() {
  private var channel: MethodChannel? = null
  private var pendingPermission: MethodChannel.Result? = null

  companion object { private const val REQ_NOTIFY = 7001 }

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    KavoraNews.ensureChannel(this)
    KavoraNews.syncSchedule(this)
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lk.kavoranews.app/native")
    channel = ch
    ch.setMethodCallHandler { call, result -> handle(call, result) }
    KavoraNews.listener = { json -> runOnUiThread { channel?.invokeMethod("alert", json) } }
  }

  override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
    KavoraNews.listener = null
    channel?.setMethodCallHandler(null)
    channel = null
    super.cleanUpFlutterEngine(flutterEngine)
  }

  override fun onResume() {
    super.onResume()
    KavoraNews.foreground = true
  }

  override fun onPause() {
    KavoraNews.foreground = false
    super.onPause()
  }

  private fun bg(block: () -> Unit) = Thread { try { block() } catch (_: Exception) {} }.start()

  private fun handle(call: MethodCall, result: MethodChannel.Result) {
    val p = KavoraNews.prefs(this)
    when (call.method) {
      "setLang" -> {
        val lang = call.argument<String>("lang") ?: "si"
        val old = p.getString("lang", "si")
        p.edit().putString("lang", if (lang == "en") "en" else "si").apply()
        if (old != p.getString("lang", "si")) bg { KavoraNews.refreshWidgets(this, true) }
        result.success(null)
      }
      "setForeground" -> {
        KavoraNews.foreground = call.argument<Boolean>("value") ?: false
        result.success(null)
      }
      "notifyPermission" -> result.success(KavoraNews.permissionState(this))
      "setAlertPrefs" -> {
        p.edit()
          .putString("notifyKind", if (call.argument<String>("kind") == "breaking") "breaking" else "all")
          .putBoolean("quiet", call.argument<Boolean>("quiet") ?: false)
          .putInt("quietFrom", call.argument<Int>("from") ?: 22)
          .putInt("quietTo", call.argument<Int>("to") ?: 6)
          .putString("notifyCats", (call.argument<String>("cats") ?: "").take(400))
          .also { e ->
            val lang = call.argument<String>("lang")
            if (lang == "si" || lang == "en" || lang == "all") e.putString("notifyLang", lang)
          }
          .apply()
        result.success(null)
      }
      "setNotify" -> {
        val on = call.argument<Boolean>("enabled") ?: false
        val lang = call.argument<String>("lang") ?: "all"
        p.edit().putBoolean("notify", on).putString("notifyLang", lang).apply()
        KavoraNews.syncSchedule(this)
        if (!on) { result.success(true); return }
        if (KavoraNews.permitted(this)) { result.success(true); return }
        if (Build.VERSION.SDK_INT >= 33 &&
          ActivityCompat.checkSelfPermission(this, android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
          pendingPermission?.success(false)
          pendingPermission = result
          p.edit().putBoolean("asked", true).apply()
          ActivityCompat.requestPermissions(this, arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFY)
        } else {
          // Notifications blocked in system settings.
          result.success(false)
        }
      }
      "pollNow" -> { bg { KavoraNews.poll(this) }; result.success(null) }
      "openNotificationSettings" -> {
        val i = if (Build.VERSION.SDK_INT >= 26) {
          Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
          Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        try { startActivity(i) } catch (_: Exception) {}
        result.success(null)
      }
      "refreshWidgets" -> { bg { KavoraNews.refreshWidgets(this, true) }; result.success(null) }
      "canPinWidget" -> result.success(
        Build.VERSION.SDK_INT >= 26 && AppWidgetManager.getInstance(this).isRequestPinAppWidgetSupported
      )
      "pinWidget" -> {
        var ok = false
        if (Build.VERSION.SDK_INT >= 26) {
          val m = AppWidgetManager.getInstance(this)
          if (m.isRequestPinAppWidgetSupported) {
            ok = try { m.requestPinAppWidget(ComponentName(this, HeadlinesWidget::class.java), null, null) } catch (_: Exception) { false }
          }
        }
        result.success(ok)
      }
      "canInstallPackages" -> result.success(
        Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls()
      )
      "openInstallSettings" -> {
        if (Build.VERSION.SDK_INT >= 26) {
          try {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
          } catch (_: Exception) {}
        }
        result.success(null)
      }
      "installApk" -> {
        val path = call.argument<String>("path")
        if (path == null) { result.success(false); return }
        result.success(installApk(File(path)))
      }
      else -> result.notImplemented()
    }
  }

  private fun installApk(f: File): Boolean {
    if (!f.exists()) return false
    return try {
      val uri = FileProvider.getUriForFile(this, "$packageName.files", f)
      val i = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, "application/vnd.android.package-archive")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      startActivity(i)
      true
    } catch (_: Exception) { false }
  }

  override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode == REQ_NOTIFY) {
      val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
      if (granted) {
        KavoraNews.ensureChannel(this)
        bg { KavoraNews.poll(this) }
      }
      pendingPermission?.success(granted)
      pendingPermission = null
    }
  }
}
