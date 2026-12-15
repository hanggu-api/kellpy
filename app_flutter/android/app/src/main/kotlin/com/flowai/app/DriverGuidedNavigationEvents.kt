package com.flowai.app

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

object DriverGuidedNavigationEvents {
    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun setSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun emit(
        type: String,
        tripId: String,
        stage: String,
        message: String? = null,
    ) {
        val event = mutableMapOf<String, Any>(
            "type" to type,
            "tripId" to tripId,
            "stage" to stage,
        )
        if (message != null) event["message"] = message
        Handler(Looper.getMainLooper()).post {
            eventSink?.success(event)
        }
    }
}
