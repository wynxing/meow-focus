package com.wynxing.meow_focus

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build

/** Local, generic and silent. No foreground service, alarm, network or remote
 * push. The original app timer owns business settlement. */
internal object QuietFocusNotifications {
    const val PERMISSION_REQUEST = 4137
    private const val CHANNEL_ID = "meow_focus_completion_quiet_v1"
    private const val NOTICE_ID = 4138
    private const val COMPANION_CHANNEL_ID = "meow_companion_nudge_quiet_v1"
    private const val COMPANION_NOTICE_ID = 4139
    private fun channelId(companion: Boolean) = if (companion) COMPANION_CHANNEL_ID else CHANNEL_ID
    private fun noticeId(companion: Boolean) = if (companion) COMPANION_NOTICE_ID else NOTICE_ID

    fun runtimeGranted(context: Context): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED

    fun available(context: Context, companion: Boolean = false): Boolean {
        if (!runtimeGranted(context)) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26) {
            val previous = manager.getNotificationChannel(channelId(companion))
            if (previous?.importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return true
    }

    fun show(context: Context, activityVisible: Boolean, companion: Boolean = false): Boolean {
        // In multi-window or when an Activity is visible, prefer in-app UI.
        if (activityVisible || !available(context, companion)) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        // Do not bypass even priority-only DND. Do not request policy access.
        if (manager.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) {
            return false
        }
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = NotificationChannel(
                channelId(companion), if (companion) "小屋轻戳（低打扰）" else "专注完成（低打扰）", NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = if (companion) "搭档主动轻戳；没有其他活动提醒" else "仅属于本人的已确认专注完成；不提示搭档活动"
                setSound(null, null)
                enableVibration(false)
                setBypassDnd(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
            if (!available(context, companion)) return false
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channelId(companion))
            else Notification.Builder(context)
        // Fixed copy, never passed via platform channel and no sensitive extras.
        @Suppress("DEPRECATION")
        builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("喵时")
            .setContentText(if (companion) "小屋有了新动态。" else "专注已完成，记得休息。")
            .setVisibility(Notification.VISIBILITY_SECRET)
            .setShowWhen(false)
            .setLocalOnly(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setPriority(Notification.PRIORITY_LOW)
            .setDefaults(0)
            .setSound(null)
            .setVibrate(null)
            .setContentIntent(MeowWidgetProvider.open(context, !companion))
        if (Build.VERSION.SDK_INT >= 26) builder.setBadgeIconType(Notification.BADGE_ICON_NONE)
        return try {
            // Android can revoke permission between the check and notify.
            manager.notify(noticeId(companion), builder.build())
            true
        } catch (_: Exception) { false }
    }

    fun cancel(context: Context, companion: Boolean? = null) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (companion != true) manager?.cancel(NOTICE_ID)
        if (companion != false) manager?.cancel(COMPANION_NOTICE_ID)
    }
}
