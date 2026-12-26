package com.nfccontrol.nfcc_mobile

import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Notification access for ORBTR. Two uses:
 *  - the auth token for MediaSessionManager.getActiveSessions() (Smart Switch);
 *  - showing calls and chosen apps' notifications on a paired computer, when the
 *    person turns that on (see PhoneAlerts.kt). Nothing is read or sent otherwise.
 */
class SmartSwitchNotificationListener : NotificationListenerService() {
    override fun onListenerConnected() {
        instance = this
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) PhoneAlerts.posted(this, sbn)
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn != null) PhoneAlerts.removed(this, sbn)
    }

    companion object {
        @Volatile
        var instance: SmartSwitchNotificationListener? = null
    }
}
