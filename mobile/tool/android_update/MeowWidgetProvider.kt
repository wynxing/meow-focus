package com.wynxing.meow_focus

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Bundle
import android.util.AtomicFile
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Cache for a *display projection*, separate from login/session preferences.
 * The no-backup directory excludes this state from Android app data restore.
 * No network, account storage, timer writes, alarms, services or notifications.
 * All callers run on this app process's main thread; small synchronous IO only.
 */
internal object WidgetCache {
    private const val FILE_NAME = "meow_widget_snapshot_v1"
    private const val MAX_BYTES = 1024
    // Do not show a prior file again in this process if privacy deletion failed.
    private var invalidated = false

    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, FILE_NAME))

    fun clear(context: Context): Boolean {
        invalidated = true
        return try {
            val f = file(context)
            f.delete()
            val base = f.baseFile
            !base.exists() && !File(base.path + ".bak").exists() &&
                !File(base.path + ".new").exists()
        } catch (_: Exception) { false }
    }

    fun write(context: Context, snapshot: WidgetWire): Boolean {
        val bytes = JSONObject(snapshot.wire()).toString().toByteArray(Charsets.UTF_8)
        if (bytes.size > MAX_BYTES) return false
        val f = file(context)
        return try {
            val out = f.startWrite()
            try {
                out.write(bytes)
                f.finishWrite(out)
                invalidated = false
                true
            } catch (_: Exception) {
                f.failWrite(out)
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    fun read(context: Context, now: Long): WidgetWire? {
        if (invalidated) return null
        return try {
            val f = file(context)
            if (!f.baseFile.exists() &&
                !File(f.baseFile.path + ".bak").exists()) return null
            val bytes = ByteArray(MAX_BYTES + 1)
            var total = 0
            f.openRead().use { input ->
                while (total < bytes.size) {
                    val count = input.read(bytes, total, bytes.size - total)
                    if (count <= 0) break
                    total += count
                }
            }
            val result = if (total in 1..MAX_BYTES) {
                val json = JSONObject(String(bytes, 0, total, Charsets.UTF_8))
                val values = json.keys().asSequence().associateWith { json.get(it) }
                WidgetWire.parse(values, now)
            } else null
            if (result == null) clear(context)
            result
        } catch (_: Exception) {
            clear(context)
            null
        }
    }
}

class MeowWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        render(context, manager, appWidgetIds)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle
    ) {
        if (appWidgetId in ids(context)) render(context, manager, intArrayOf(appWidgetId))
    }

    override fun onDisabled(context: Context) {
        WidgetCache.clear(context)
    }

    companion object {
        internal const val OPEN_ACTION = "com.wynxing.meow_focus.WIDGET_OPEN"
        internal const val DESTINATION = "meow_widget_destination"

        internal fun ids(context: Context): IntArray =
            AppWidgetManager.getInstance(context)
                .getAppWidgetIds(ComponentName(context, MeowWidgetProvider::class.java))

        /** Only the two ordinary app destinations are allowed. No operation. */
        internal fun destination(intent: Intent?): String? {
            if (intent?.action != OPEN_ACTION) return null
            return try {
                val value = intent.getStringExtra(DESTINATION)
                intent.removeExtra(DESTINATION)
                value?.takeIf { it == "/room" || it == "/focus" }
            } catch (_: Exception) { null }
        }

        internal fun open(context: Context, focus: Boolean): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = OPEN_ACTION
                putExtra(DESTINATION, if (focus) "/focus" else "/room")
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(
                context, if (focus) 2 else 1, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        /** Clear stale content even if deletion fails, then surface failure. */
        internal fun clearAndRender(context: Context): Boolean {
            val success = WidgetCache.clear(context)
            render(context, AppWidgetManager.getInstance(context), ids(context), blank = true)
            return success
        }

        /** Returns false on invalid or unpersistable state; never preserves
         * a previous snapshot as a fallback. With no installed widgets we
         * do not keep a cache at all. */
        internal fun replace(context: Context, arguments: Any?): Boolean {
            val manager = AppWidgetManager.getInstance(context)
            val installed = ids(context)
            if (arguments == null || installed.isEmpty()) {
                return clearAndRender(context)
            }
            val snapshot = (arguments as? Map<*, *>)?.let {
                WidgetWire.parse(it, System.currentTimeMillis())
            }
            if (snapshot == null || !WidgetCache.write(context, snapshot)) {
                clearAndRender(context)
                return false
            }
            render(context, manager, installed)
            return true
        }

        private fun date(time: Long): String =
            SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date(time))

        private fun render(
            context: Context, manager: AppWidgetManager, ids: IntArray, blank: Boolean = false
        ) {
            if (ids.isEmpty()) return
            val now = System.currentTimeMillis()
            val value = if (blank) null else WidgetCache.read(context, now)
            val remaining = value?.remainingMinutes(now)
            val views = RemoteViews(context.packageName, R.layout.meow_widget)
            views.setOnClickPendingIntent(R.id.meow_widget_root, open(context, remaining != null))
            views.setOnClickPendingIntent(R.id.meow_widget_cat, open(context, false))
            if (value == null) {
                views.setImageViewResource(R.id.meow_widget_cat, android.R.drawable.ic_dialog_info)
                views.setTextViewText(R.id.meow_widget_title, "喵时 · 小屋")
                views.setTextViewText(R.id.meow_widget_vibe, "打开 App 同步")
                views.setTextViewText(R.id.meow_widget_observed, "暂无可信观察")
                views.setTextViewText(R.id.meow_widget_focus, "仅显示最近状态")
            } else {
                // Full original 1024x1024 alpha image, downsample on decode to
                // 256x256 for Binder; never crop, split, animate or make a fake cat.
                val bitmap = try {
                    context.assets.open(value.assetPath(now)).use {
                        BitmapFactory.decodeStream(it, null,
                            BitmapFactory.Options().apply { inSampleSize = 4 })
                    }
                } catch (_: Exception) { null }
                if (bitmap != null) views.setImageViewBitmap(R.id.meow_widget_cat, bitmap)
                else views.setImageViewResource(R.id.meow_widget_cat, android.R.drawable.ic_dialog_info)
                views.setTextViewText(R.id.meow_widget_title, "喵时 · 小屋")
                views.setTextViewText(R.id.meow_widget_vibe, when (value.vibe) {
                    "needsCare" -> "等你照顾"
                    "playful" -> "开心相伴"
                    else -> "安静陪伴"
                })
                views.setTextViewText(R.id.meow_widget_observed, "小猫观察 ${date(value.catObservedAt)}")
                val confirmed = value.focusConfirmedAt
                val deadline = value.focusDeadline
                views.setTextViewText(R.id.meow_widget_focus,
                    if (remaining == null || confirmed == null || deadline == null) "打开 App 专注"
                    else if (remaining == 0L) "预计已到点 · 打开确认\n原截止 ${date(deadline)}"
                    else "计时确认 ${date(confirmed)}\n更新 ${date(now)} · 约 $remaining 分\n预计结束 ${date(deadline)}")
            }
            // Send separately rather than duplicating a bitmap into a single
            // Binder transaction for several host instances.
            for (id in ids) {
                try {
                    manager.updateAppWidget(id, views)
                } catch (_: Exception) {
                    // No business effect. Host/system may defer an update.
                }
            }
        }
    }
}
