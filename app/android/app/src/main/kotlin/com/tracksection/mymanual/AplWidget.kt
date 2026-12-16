package com.tracksection.mymanual

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

/**
 * An APL sheet on the home screen. One widget shows one APL: 4x1 with the
 * title and a search button, or, made taller, also the first three part
 * numbers. The app sends each shown APL's title, rows and preview (publish);
 * the widget only reads them, so it works offline and never refreshes on a
 * timer. An APL taken off the server shows "APL sudah diganti", and a tap
 * lets the user pick another one in the app.
 */
class AplWidget : AppWidgetProvider() {
    companion object {
        const val PINNED = "com.tracksection.mymanual.APL_WIDGET_PINNED"
        const val EXTRA_WIDGET = "apl_widget"
        const val EXTRA_APL = "apl"
        const val EXTRA_FIND = "apl_find"
        const val EXTRA_CELL = "apl_cell"
        private const val PREFS = "apl_widget"
        private val ROWS = listOf(
            Triple(R.id.apl_row1, R.id.apl_pn1, Pair(R.id.apl_desc1, R.id.apl_qty1)),
            Triple(R.id.apl_row2, R.id.apl_pn2, Pair(R.id.apl_desc2, R.id.apl_qty2)),
            Triple(R.id.apl_row3, R.id.apl_pn3, Pair(R.id.apl_desc3, R.id.apl_qty3)),
        )

        private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        private fun thumbFile(context: Context, key: String) =
            File(File(context.filesDir, "apl_widget"), key.replace(Regex("[^A-Za-z0-9._-]"), "_") + ".png")

        fun supported(context: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                AppWidgetManager.getInstance(context).isRequestPinAppWidgetSupported

        /** Asks the launcher to place a widget for [key]; false where it can't. */
        fun pin(context: Context, key: String): Boolean {
            if (!supported(context)) return false
            val callback = Intent(context, AplWidget::class.java).setAction(PINNED).putExtra(EXTRA_APL, key)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val pending = PendingIntent.getBroadcast(context, key.hashCode(), callback, flags)
            return AppWidgetManager.getInstance(context)
                .requestPinAppWidget(ComponentName(context, AplWidget::class.java), null, pending)
        }

        /** Stores what the widgets of [key] show, then redraws them. */
        fun publish(context: Context, key: String, data: String, thumb: ByteArray?) {
            val file = thumbFile(context, key)
            if (thumb != null) {
                file.parentFile?.mkdirs()
                file.writeBytes(thumb)
            }
            prefs(context).edit().putString("d_$key", data).apply()
            updateAll(context)
        }

        /** The APL of every widget, with the version (sha) it shows. */
        fun bound(context: Context): Map<String, String> {
            val p = prefs(context)
            val ids = AppWidgetManager.getInstance(context)
                .getAppWidgetIds(ComponentName(context, AplWidget::class.java))
            val out = mutableMapOf<String, String>()
            for (id in ids) {
                val key = p.getString("w_$id", null) ?: continue
                val data = p.getString("d_$key", null)
                out[key] = data?.let { runCatching { JSONObject(it).optString("sha") }.getOrNull() } ?: ""
            }
            return out
        }

        fun bind(context: Context, widget: Int, key: String) {
            prefs(context).edit().putString("w_$widget", key).apply()
            update(context, AppWidgetManager.getInstance(context), widget)
        }

        /** APL taken off the server: their widgets ask for another one. */
        fun retire(context: Context, keys: List<String>) {
            val e = prefs(context).edit()
            for (key in keys) {
                e.remove("d_$key")
                thumbFile(context, key).delete()
            }
            e.apply()
            updateAll(context)
        }

        private fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            for (id in mgr.getAppWidgetIds(ComponentName(context, AplWidget::class.java))) update(context, mgr, id)
        }

        private fun open(context: Context, widget: Int, what: String, fill: Intent.() -> Unit): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                // A different address per widget and button, so Android keeps
                // each button's extras apart.
                .setData(Uri.parse("mymanual://apl/$widget/$what"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(EXTRA_WIDGET, widget)
            intent.fill()
            return PendingIntent.getActivity(
                context, (widget.toString() + what).hashCode(), intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun views(context: Context, widget: Int, large: Boolean): RemoteViews {
            val p = prefs(context)
            val key = p.getString("w_$widget", null)
            val data = key?.let { p.getString("d_$it", null) }?.let { runCatching { JSONObject(it) }.getOrNull() }
            val v = RemoteViews(context.packageName, if (large && data != null) R.layout.apl_widget_large else R.layout.apl_widget_small)
            if (data == null) {
                // Not chosen yet, or the APL was replaced on the server.
                v.setTextViewText(R.id.apl_title, if (key == null) "Pilih APL" else "APL sudah diganti")
                v.setTextViewText(R.id.apl_meta, "Tap untuk memilih APL")
                v.setViewVisibility(R.id.apl_thumb, View.GONE)
                v.setViewVisibility(R.id.apl_search, View.GONE)
                v.setOnClickPendingIntent(R.id.apl_root, open(context, widget, "pick") {})
                return v
            }
            v.setTextViewText(R.id.apl_title, data.optString("title"))
            v.setTextViewText(R.id.apl_meta, data.optString("meta"))
            v.setOnClickPendingIntent(R.id.apl_root, open(context, widget, "sheet") { putExtra(EXTRA_APL, key) })
            v.setOnClickPendingIntent(R.id.apl_search, open(context, widget, "find") {
                putExtra(EXTRA_APL, key)
                putExtra(EXTRA_FIND, true)
            })
            if (!large) {
                val thumb = thumbFile(context, key!!)
                val bitmap = if (thumb.exists()) BitmapFactory.decodeFile(thumb.path) else null
                if (bitmap != null) {
                    v.setImageViewBitmap(R.id.apl_thumb, bitmap)
                    v.setViewVisibility(R.id.apl_thumb, View.VISIBLE)
                } else {
                    v.setViewVisibility(R.id.apl_thumb, View.GONE)
                }
                return v
            }
            val rows = data.optJSONArray("rows")
            ROWS.forEachIndexed { i, (row, pn, rest) ->
                val r = rows?.optJSONObject(i)
                if (r == null) {
                    v.setViewVisibility(row, View.GONE)
                    return@forEachIndexed
                }
                v.setViewVisibility(row, View.VISIBLE)
                v.setTextViewText(pn, r.optString("pn"))
                v.setTextViewText(rest.first, r.optString("desc"))
                v.setTextViewText(rest.second, r.optString("qty"))
                v.setOnClickPendingIntent(row, open(context, widget, "cell$i") {
                    putExtra(EXTRA_APL, key)
                    putExtra(EXTRA_CELL, r.optString("ref"))
                })
            }
            return v
        }

        fun update(context: Context, mgr: AppWidgetManager, widget: Int) {
            val views = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Android 12+: the launcher picks the layout for the size.
                RemoteViews(
                    mapOf(
                        SizeF(200f, 40f) to views(context, widget, false),
                        SizeF(200f, 130f) to views(context, widget, true),
                    ),
                )
            } else {
                val minHeight = mgr.getAppWidgetOptions(widget).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
                views(context, widget, minHeight >= 130)
            }
            mgr.updateAppWidget(widget, views)
        }
    }

    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        for (id in ids) update(context, mgr, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, mgr: AppWidgetManager, id: Int, options: Bundle) {
        update(context, mgr, id)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = prefs(context).edit()
        for (id in ids) e.remove("w_$id")
        e.apply()
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == PINNED) {
            val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            val key = intent.getStringExtra(EXTRA_APL)
            if (id != AppWidgetManager.INVALID_APPWIDGET_ID && key != null) bind(context, id, key)
            return
        }
        super.onReceive(context, intent)
    }
}
