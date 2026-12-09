package lk.kavoranews.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

/** Breaking-news alerts + home-screen widget data (shared by the activity, worker and widget). */
object KavoraNews {
  const val SITE = "https://kavoranewslk.github.io"
  private const val SB = "https://vsxrvnhqafnvxsxaovuv.supabase.co"
  private const val KEY = "sb_publishable_Xl4zTylcAV3Yn-f-4CPRQg_wAluAiu7"
  const val CHANNEL = "breaking"
  const val CHANNEL_QUIET = "quiet"

  @Volatile var pendingUrl: String? = null
  @Volatile var foreground = false
  @Volatile var listener: ((String) -> Unit)? = null

  fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("kavora", Context.MODE_PRIVATE)

  fun version(c: Context): String = try {
    c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: "0"
  } catch (_: Exception) { "0" }

  fun permitted(c: Context): Boolean {
    if (Build.VERSION.SDK_INT >= 33 &&
      ContextCompat.checkSelfPermission(c, android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return false
    return NotificationManagerCompat.from(c).areNotificationsEnabled()
  }

  fun permissionState(c: Context): String = when {
    permitted(c) -> "granted"
    Build.VERSION.SDK_INT < 33 || prefs(c).getBoolean("asked", false) -> "denied"
    else -> "default"
  }

  /** Background polling is needed only for alerts or when a widget is on the home screen. */
  fun syncSchedule(c: Context) {
    if (prefs(c).getBoolean("notify", false) || widgetIds(c).isNotEmpty()) schedule(c)
    else WorkManager.getInstance(c).cancelUniqueWork("kavora-news")
  }

  fun prefsJson(c: Context): String {
    val p = prefs(c)
    val perm = when {
      permitted(c) -> "granted"
      Build.VERSION.SDK_INT < 33 || p.getBoolean("asked", false) -> "denied"
      else -> "default"
    }
    return JSONObject()
      .put("notify", p.getBoolean("notify", false))
      .put("notifyLang", p.getString("notifyLang", "all"))
      .put("notifyKind", p.getString("notifyKind", "all"))
      .put("quiet", p.getBoolean("quiet", false))
      .put("permission", perm)
      .toString()
  }

  /** Site URL to open for a VIEW intent (App Link, kavoranews://, notification, widget). */
  fun urlFromIntent(i: Intent?): String? {
    val d: Uri = i?.data ?: return null
    return when (d.scheme) {
      "https", "http" -> if (d.host == "kavoranewslk.github.io") d.toString().replaceFirst("http://", "https://") else null
      "kavoranews" -> {
        val parts = listOfNotNull(d.host?.takeIf { it.isNotEmpty() && it != "open" }, d.path?.trim('/')?.takeIf { it.isNotEmpty() })
        SITE + "/" + parts.joinToString("/") + (d.query?.let { "?$it" } ?: "")
      }
      else -> null
    }
  }

  private fun abs(u: String): String = when {
    u.startsWith("https://") -> u
    u.startsWith("/") -> SITE + u
    else -> "$SITE/$u"
  }

  private fun get(path: String): String? = try {
    val c = URL("$SB/rest/v1/$path").openConnection() as HttpURLConnection
    c.connectTimeout = 15_000
    c.readTimeout = 20_000
    c.setRequestProperty("apikey", KEY)
    c.setRequestProperty("Accept", "application/json")
    try {
      if (c.responseCode == 200) c.inputStream.bufferedReader().use { it.readText() } else null
    } finally { c.disconnect() }
  } catch (_: Exception) { null }

  private fun str(o: JSONObject, k: String): String = if (o.isNull(k)) "" else o.optString(k, "")

  fun ensureChannel(c: Context) {
    if (Build.VERSION.SDK_INT < 26) return
    val m = c.getSystemService(NotificationManager::class.java) ?: return
    if (m.getNotificationChannel(CHANNEL) != null) return
    val ch = NotificationChannel(CHANNEL, "Breaking news · නවතම පුවත්", NotificationManager.IMPORTANCE_HIGH)
    ch.description = "Important news from Kavora News"
    ch.enableLights(true)
    ch.lightColor = 0xFFC8102E.toInt()
    m.createNotificationChannel(ch)
  }

  fun schedule(c: Context) {
    val req = PeriodicWorkRequest.Builder(NewsWorker::class.java, 15, TimeUnit.MINUTES)
      .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
      .build()
    WorkManager.getInstance(c).enqueueUniquePeriodicWork("kavora-news", ExistingPeriodicWorkPolicy.KEEP, req)
  }

  /** Checks the feed. In the foreground → in-app banner, otherwise → system notification. */
  @Synchronized
  fun poll(c: Context) {
    val p = prefs(c)
    val last = p.getLong("lastId", 0L)
    val q = "app_notifications?select=id,title,body,url,image,lang,kind,category,created_at&order=id.desc&limit=10" +
      (if (last > 0) "&id=gt.$last" else "")
    val arr = get(q)?.let { try { JSONArray(it) } catch (_: Exception) { null } } ?: return
    if (arr.length() == 0) return
    var max = last
    val items = ArrayList<JSONObject>()
    for (i in 0 until arr.length()) {
      val o = arr.optJSONObject(i) ?: continue
      max = maxOf(max, o.optLong("id"))
      items.add(o)
    }
    p.edit().putLong("lastId", max).apply()
    if (last == 0L) return // first run: don't replay old alerts
    refreshWidgets(c, true)
    if (!p.getBoolean("notify", false)) return
    val nl = p.getString("notifyLang", "all") ?: "all"
    val breakingOnly = p.getString("notifyKind", "all") == "breaking"
    val quiet = inQuietHours(p)
    val cats = (p.getString("notifyCats", "") ?: "").split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet()
    items.sortedBy { it.optLong("id") }
      .filter { val l = str(it, "lang"); nl == "all" || l.isEmpty() || l == nl }
      .filter { !breakingOnly || str(it, "kind") == "breaking" }
      .filter { val cat = str(it, "category"); cats.isEmpty() || cat.isEmpty() || cats.contains(cat) }
      .takeLast(3)
      .forEach { o ->
        val l = listener
        if (foreground && l != null) l(o.toString()) else notify(c, o, silent = quiet)
      }
  }

  private fun bitmap(u: String): Bitmap? = try {
    val c = URL(u).openConnection() as HttpURLConnection
    c.connectTimeout = 10_000
    c.readTimeout = 15_000
    try { c.inputStream.use { BitmapFactory.decodeStream(it) } } finally { c.disconnect() }
  } catch (_: Exception) { null }

  private fun openIntent(c: Context, url: String, req: Int): PendingIntent {
    val i = Intent(c, MainActivity::class.java).apply {
      action = Intent.ACTION_VIEW
      data = Uri.parse(abs(url))
      flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
    }
    return PendingIntent.getActivity(c, req, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
  }

  /** Quiet hours (device local time): alerts still arrive, but without sound or vibration. */
  fun inQuietHours(p: SharedPreferences): Boolean {
    if (!p.getBoolean("quiet", false)) return false
    val from = p.getInt("quietFrom", 22); val to = p.getInt("quietTo", 6)
    val h = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
    return if (from == to) false else if (from < to) h in from until to else h >= from || h < to
  }

  fun ensureQuietChannel(c: Context) {
    if (Build.VERSION.SDK_INT < 26) return
    val m = c.getSystemService(NotificationManager::class.java) ?: return
    if (m.getNotificationChannel(CHANNEL_QUIET) != null) return
    val ch = NotificationChannel(CHANNEL_QUIET, "Quiet hours · නිහඬ කාලය", NotificationManager.IMPORTANCE_LOW)
    ch.description = "News alerts during your quiet hours (no sound)"
    ch.setSound(null, null)
    ch.enableVibration(false)
    m.createNotificationChannel(ch)
  }

  fun notify(c: Context, o: JSONObject, silent: Boolean = false) {
    if (!permitted(c)) return
    ensureChannel(c)
    if (silent) ensureQuietChannel(c)
    val id = (o.optLong("id") % Int.MAX_VALUE).toInt()
    val title = str(o, "title")
    val body = str(o, "body")
    val url = str(o, "url").ifEmpty { "/" }
    val b = NotificationCompat.Builder(c, if (silent) CHANNEL_QUIET else CHANNEL)
      .setSmallIcon(R.drawable.kavora_ic_notif)
      .setSilent(silent)
      .setColor(0xFFC8102E.toInt())
      .setContentTitle(title)
      .setContentText(body)
      .setStyle(NotificationCompat.BigTextStyle().bigText(body))
      .setSubText(if (str(o, "kind") == "breaking") "⚡ Breaking" else null)
      .setPriority(if (silent) NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_HIGH)
      .setCategory(NotificationCompat.CATEGORY_MESSAGE)
      .setAutoCancel(true)
      .setContentIntent(openIntent(c, url + (if (url.contains('?')) "&" else "?") + "ka=" + o.optLong("id"), id))
    val img = str(o, "image")
    if (img.isNotEmpty()) {
      bitmap(abs(img))?.let { bm ->
        b.setLargeIcon(bm)
        b.setStyle(NotificationCompat.BigPictureStyle().bigPicture(bm).setSummaryText(body))
      }
    }
    try { NotificationManagerCompat.from(c).notify(id, b.build()) } catch (_: SecurityException) {}
  }

  /* ------------------------------------------------------------------ widget */

  private val CATS = mapOf(
    "local" to ("දේශීය" to "Local"), "world" to ("ලෝක" to "World"), "business" to ("ව්‍යාපාර" to "Business"),
    "sports" to ("ක්‍රීඩා" to "Sports"), "tech" to ("තාක්ෂණ" to "Tech"), "entertainment" to ("විනෝදාස්වාද" to "Entertainment"),
    "health" to ("සෞඛ්‍ය" to "Health"), "politics" to ("දේශපාලන" to "Politics")
  )

  private fun parseTime(iso: String): Long = try {
    val f = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US)
    f.timeZone = TimeZone.getTimeZone("UTC")
    f.parse(iso.take(19))?.time ?: 0L
  } catch (_: Exception) { 0L }

  /** Downloads the latest headlines (at most every 10 min unless forced) and redraws all widgets. */
  fun refreshWidgets(c: Context, force: Boolean = false) {
    val ids = widgetIds(c)
    if (ids.isEmpty()) return
    val p = prefs(c)
    val lang = if (p.getString("lang", "si") == "en") "en" else "si"
    val fresh = System.currentTimeMillis() - p.getLong("widgetAt", 0L) < 10 * 60_000L && p.getString("widgetLang", "") == lang
    if (force || !fresh) {
      val q = "articles?select=slug,title,category,published_at&lang=eq.$lang&order=published_at.desc&limit=4"
      get(q)?.let { body ->
        if (body.trim().startsWith("[")) {
          p.edit().putString("widget", body).putString("widgetLang", lang).putLong("widgetAt", System.currentTimeMillis()).apply()
        }
      }
    }
    render(c, ids)
  }

  fun widgetIds(c: Context): IntArray =
    AppWidgetManager.getInstance(c).getAppWidgetIds(ComponentName(c, HeadlinesWidget::class.java))

  fun render(c: Context, ids: IntArray) {
    if (ids.isEmpty()) return
    val p = prefs(c)
    val si = (p.getString("lang", "si") ?: "si") != "en"
    val arr = try { JSONArray(p.getString("widget", "[]")) } catch (_: Exception) { JSONArray() }
    val v = RemoteViews(c.packageName, R.layout.kavora_widget)
    v.setTextViewText(R.id.kw_sub, if (si) "නවතම පුවත්" else "Latest news")
    v.setOnClickPendingIntent(R.id.kw_head, openIntent(c, "/", 41000))
    val refresh = Intent(c, HeadlinesWidget::class.java).setAction(HeadlinesWidget.ACTION_REFRESH)
    v.setOnClickPendingIntent(
      R.id.kw_refresh,
      PendingIntent.getBroadcast(c, 41001, refresh, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    )
    val rows = intArrayOf(R.id.kw_r1, R.id.kw_r2, R.id.kw_r3, R.id.kw_r4)
    val titles = intArrayOf(R.id.kw_t1, R.id.kw_t2, R.id.kw_t3, R.id.kw_t4)
    val metas = intArrayOf(R.id.kw_m1, R.id.kw_m2, R.id.kw_m3, R.id.kw_m4)
    val now = System.currentTimeMillis()
    for (i in rows.indices) {
      val o = if (i < arr.length()) arr.optJSONObject(i) else null
      if (o == null) { v.setViewVisibility(rows[i], View.GONE); continue }
      v.setViewVisibility(rows[i], View.VISIBLE)
      v.setTextViewText(titles[i], str(o, "title"))
      val cat = str(o, "category")
      val label = CATS[cat]?.let { if (si) it.first else it.second } ?: cat
      val t = parseTime(str(o, "published_at"))
      val ago = if (t > 0) DateUtils.getRelativeTimeSpanString(t, now, DateUtils.MINUTE_IN_MILLIS, DateUtils.FORMAT_ABBREV_RELATIVE).toString() else ""
      v.setTextViewText(metas[i], listOf(label.uppercase(), ago).filter { it.isNotEmpty() }.joinToString("  ·  "))
      v.setOnClickPendingIntent(rows[i], openIntent(c, "/read.html?s=" + Uri.encode(str(o, "slug")), 41010 + i))
    }
    v.setViewVisibility(R.id.kw_empty, if (arr.length() == 0) View.VISIBLE else View.GONE)
    v.setTextViewText(R.id.kw_empty, if (si) "පුවත් පූරණය වෙමින්… ↻ ඔබන්න" else "Loading news… tap ↻")
    AppWidgetManager.getInstance(c).updateAppWidget(ids, v)
  }
}

class NewsWorker(c: Context, params: WorkerParameters) : Worker(c, params) {
  override fun doWork(): Result {
    KavoraNews.poll(applicationContext)
    KavoraNews.refreshWidgets(applicationContext)
    return Result.success()
  }
}
