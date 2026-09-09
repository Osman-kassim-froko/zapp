package com.example.zapp

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject

class SmsCaptureReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages.isEmpty()) return

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val existing = JSONArray(prefs.getString("flutter.pending_sms", "[]") ?: "[]")
        for (message in messages) {
            existing.put(
                JSONObject()
                    .put("a", message.originatingAddress ?: "")
                    .put("b", message.messageBody ?: "")
                    .put("d", message.timestampMillis),
            )
        }
        prefs.edit().putString("flutter.pending_sms", existing.toString()).apply()
        context.sendBroadcast(
            Intent(context, BalanceWidgetProvider::class.java)
                .setAction(BalanceWidgetProvider.ACTION_REFRESH),
        )
    }
}
