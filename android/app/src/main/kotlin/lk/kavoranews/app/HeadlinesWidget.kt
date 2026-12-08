package lk.kavoranews.app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent

/** Home-screen widget: the latest 4 headlines in the reader's language. */
class HeadlinesWidget : AppWidgetProvider() {
  companion object { const val ACTION_REFRESH = "lk.kavoranews.app.WIDGET_REFRESH" }

  override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
    KavoraNews.render(c, ids)
    val pending = goAsync()
    Thread {
      try { KavoraNews.refreshWidgets(c) } finally { pending.finish() }
    }.start()
  }

  override fun onEnabled(c: Context) {
    KavoraNews.schedule(c)
  }

  override fun onDisabled(c: Context) {
    KavoraNews.syncSchedule(c)
  }

  override fun onReceive(c: Context, intent: Intent) {
    super.onReceive(c, intent)
    if (intent.action == ACTION_REFRESH) {
      val pending = goAsync()
      Thread {
        try { KavoraNews.refreshWidgets(c, true) } finally { pending.finish() }
      }.start()
    }
  }
}
