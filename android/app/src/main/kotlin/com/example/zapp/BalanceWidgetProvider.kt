package com.example.zapp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.NumberFormat
import java.util.Locale

class BalanceWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
    ) {
        for (id in ids) update(context, manager, id)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_REFRESH -> {
                val manager = AppWidgetManager.getInstance(context)
                val provider = ComponentName(context, BalanceWidgetProvider::class.java)
                updateAll(context, manager, provider)
            }
            ACTION_TOGGLE_BALANCE -> {
                val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, INVALID_ID)
                if (id != INVALID_ID) {
                    val state = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    val key = visibleKey(id)
                    state.edit().putBoolean(key, !state.getBoolean(key, false)).apply()
                    update(context, AppWidgetManager.getInstance(context), id)
                }
            }
        }
    }

    private fun update(context: Context, manager: AppWidgetManager, id: Int) {
        val views = RemoteViews(context.packageName, R.layout.balance_widget)
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val widgetState = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val visible = widgetState.getBoolean(visibleKey(id), true)
        val currency = prefs.getString("flutter.mainCurrency", null)
        val cache = prefs.getString("flutter.cache_v2", null)
        val hasPendingSms = prefs.getString("flutter.pending_sms", "[]") != "[]"
        var total = 0.0
        var selectedCurrency = currency ?: "GHS"

        views.setImageViewResource(
            R.id.widget_eye,
            if (visible) R.drawable.ic_visibility else R.drawable.ic_visibility_off,
        )

        if (cache != null) {
            try {
                val wallets = JSONObject(cache).getJSONObject("wallets")
                val names = wallets.keys()
                while (names.hasNext()) {
                    val wallet = wallets.getJSONObject(names.next())
                    val walletCurrency = wallet.optString("currency", "GHS")
                    if (currency == null && total == 0.0) selectedCurrency = walletCurrency
                    if (walletCurrency == selectedCurrency && !wallet.isNull("balance")) {
                        total += wallet.getDouble("balance")
                    }
                }
            } catch (_: Exception) {
                views.setTextViewText(R.id.widget_balance, "Unavailable")
            }
        }

        if (cache != null) {
            views.setTextViewText(
                R.id.widget_balance,
                if (visible) formatMoney(total, selectedCurrency) else "••••••",
            )
            views.setTextViewText(
                R.id.widget_status,
                if (hasPendingSms) "New activity detected" else "",
            )
        } else {
            views.setTextViewText(R.id.widget_balance, "Open zApp to sync")
            views.setTextViewText(R.id.widget_status, "No balance available")
        }

        val toggleIntent = Intent(context, BalanceWidgetProvider::class.java).apply {
            action = ACTION_TOGGLE_BALANCE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        }
        views.setOnClickPendingIntent(
            R.id.widget_eye,
            PendingIntent.getBroadcast(
                context,
                id,
                toggleIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context,
                    0,
                    launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        }
        manager.updateAppWidget(id, views)
    }

    companion object {
        const val ACTION_REFRESH = "com.example.zapp.REFRESH_WIDGET"
        private const val ACTION_TOGGLE_BALANCE = "com.example.zapp.TOGGLE_BALANCE"
        private const val PREFS_NAME = "zapp_widget_state"
        private const val INVALID_ID = -1

        private fun visibleKey(id: Int): String = "balance_visible_$id"

        fun updateAll(context: Context, manager: AppWidgetManager, provider: ComponentName) {
            val ids = manager.getAppWidgetIds(provider)
            for (id in ids) BalanceWidgetProvider().update(context, manager, id)
        }

        private fun formatMoney(value: Double, currencyCode: String): String {
            return try {
                NumberFormat.getCurrencyInstance(Locale.getDefault()).apply {
                    currency = java.util.Currency.getInstance(currencyCode)
                    maximumFractionDigits = 2
                }.format(value)
            } catch (_: Exception) {
                "${currencyCode} ${"%.2f".format(Locale.US, value)}"
            }
        }
    }
}