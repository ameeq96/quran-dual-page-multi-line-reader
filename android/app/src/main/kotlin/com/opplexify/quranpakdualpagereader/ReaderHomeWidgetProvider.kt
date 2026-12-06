package com.opplexify.quranpakdualpagereader

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import java.util.Locale
import org.json.JSONObject

class ReaderHomeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) { refresh(context) }
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED || intent.action == Intent.ACTION_BOOT_COMPLETED) refresh(context)
    }
    companion object {
        const val ACTION_OPEN = "com.opplexify.quran.OPEN_READING_WIDGET"
        private const val PREFS = "reader_home_widget"
        fun save(context: Context, values: Map<*, *>) {
            val snapshot = JSONObject()
            for (key in listOf("chapter", "edition", "language")) {
                snapshot.put(key, (values[key] as? String).orEmpty().take(160))
            }
            snapshot.put("page", ((values["page"] as? Number)?.toInt() ?: 1).coerceIn(1, 10000))
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("snapshot", snapshot.toString()).apply()
            refresh(context)
        }
        fun pin(activity: Activity): Boolean = try {
            val manager = activity.getSystemService(AppWidgetManager::class.java)
            Build.VERSION.SDK_INT >= 26 && activity.hasWindowFocus() && manager.isRequestPinAppWidgetSupported &&
                manager.requestPinAppWidget(ComponentName(activity, ReaderHomeWidgetProvider::class.java), null, null)
        } catch (_: Exception) { false }
        fun refresh(context: Context) {
            try {
                val manager = context.getSystemService(AppWidgetManager::class.java)
                val ids = manager.getAppWidgetIds(ComponentName(context, ReaderHomeWidgetProvider::class.java))
                if (ids.isEmpty()) return
                val snapshot = JSONObject(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("snapshot", "{}") ?: "{}")
                val code = snapshot.optString("language", "en").let { if (it in listOf("ur", "ar")) it else "en" }
                val locale = Locale(code)
                val config = Configuration(context.resources.configuration).apply { setLocale(locale); setLayoutDirection(locale) }
                val translated = context.createConfigurationContext(config)
                val views = RemoteViews(context.packageName, R.layout.reader_home_widget)
                views.setInt(R.id.reader_widget_root, "setLayoutDirection", if (code == "en") View.LAYOUT_DIRECTION_LTR else View.LAYOUT_DIRECTION_RTL)
                views.setTextViewText(R.id.reader_widget_title, translated.getString(R.string.reader_widget_title))
                views.setTextViewText(R.id.reader_widget_chapter, snapshot.optString("chapter").ifBlank { translated.getString(R.string.reader_widget_title) })
                views.setTextViewText(R.id.reader_widget_page, if (snapshot.has("page")) translated.getString(R.string.reader_widget_page, snapshot.optString("edition"), snapshot.optInt("page", 1)) else translated.getString(R.string.reader_widget_setup))
                views.setTextViewText(R.id.reader_widget_open, translated.getString(R.string.reader_widget_open))
                val open = Intent(context, MainActivity::class.java).setAction(ACTION_OPEN)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                val pending = PendingIntent.getActivity(context, 9168, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                views.setOnClickPendingIntent(R.id.reader_widget_root, pending)
                views.setOnClickPendingIntent(R.id.reader_widget_open, pending)
                manager.updateAppWidget(ids, views)
            } catch (_: Exception) { /* Launcher failures must not affect the reader. */ }
        }
    }
}
