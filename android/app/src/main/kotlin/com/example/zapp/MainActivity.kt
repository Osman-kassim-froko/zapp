package com.example.zapp

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zapp/widget")
			.setMethodCallHandler { call, result ->
				when (call.method) {
					"update" -> {
						val manager = AppWidgetManager.getInstance(this)
						val provider = ComponentName(this, BalanceWidgetProvider::class.java)
						BalanceWidgetProvider.updateAll(this, manager, provider)
						result.success(null)
					}
					else -> result.notImplemented()
				}
			}
	}
}
