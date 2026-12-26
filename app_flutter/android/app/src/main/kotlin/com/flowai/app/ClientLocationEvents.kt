package com.flowai.app

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

internal object ClientLocationEvents {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun setSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun sendSyncResult(event: Map<String, Any?>) {
        mainHandler.post { eventSink?.success(event) }
    }

    fun sendError(code: String, message: String) {
        mainHandler.post { eventSink?.error(code, message, null) }
    }
}
