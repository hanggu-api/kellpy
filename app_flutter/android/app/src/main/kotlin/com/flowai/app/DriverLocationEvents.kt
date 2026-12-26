package com.flowai.app

import android.location.Location
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

internal object DriverLocationEvents {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun setSink(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun sendLocation(location: Location) {
        val event = mapOf(
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "timestamp" to location.time,
            "accuracy" to location.accuracy.toDouble(),
            "altitude" to location.altitude,
            "altitudeAccuracy" to location.verticalAccuracy(),
            "heading" to location.bearingValue(),
            "headingAccuracy" to location.bearingAccuracy(),
            "speed" to location.speedValue(),
            "speedAccuracy" to location.speedAccuracy(),
        )
        mainHandler.post { eventSink?.success(event) }
    }

    fun sendLocationFilterRejection(
        role: String,
        timestamp: Long,
        message: String,
    ) {
        val event = mapOf(
            "event" to "sync_result",
            "role" to role,
            "timestamp" to timestamp,
            "accepted" to false,
            "locationStatePersisted" to false,
            "retryable" to true,
            "error" to message,
            "source" to "location_filter",
        )
        if (role == FastLocationSyncService.ROLE_CLIENT_COMMON ||
            role == FastLocationSyncService.ROLE_CLIENT
        ) {
            ClientLocationEvents.sendSyncResult(event)
        } else {
            mainHandler.post { eventSink?.success(event) }
        }
    }

    fun sendError(code: String, message: String) {
        mainHandler.post { eventSink?.error(code, message, null) }
    }

    fun sendSyncResult(
        role: String,
        timestamp: Long,
        accepted: Boolean,
        locationStatePersisted: Boolean,
        retryable: Boolean,
        error: String? = null,
        nativeSyncIntervalSeconds: Int? = null,
        sentPayload: String? = null,
        backendResponse: String? = null,
        httpStatusCode: Int? = null,
    ) {
        val event = mutableMapOf<String, Any?>(
            "event" to "sync_result",
            "role" to role,
            "timestamp" to timestamp,
            "accepted" to accepted,
            "locationStatePersisted" to locationStatePersisted,
            "retryable" to retryable,
        )
        if (error != null) event["error"] = error
        if (nativeSyncIntervalSeconds != null) {
            event["nativeSyncIntervalSeconds"] = nativeSyncIntervalSeconds
        }
        if (sentPayload != null) event["sentPayload"] = sentPayload
        if (backendResponse != null) event["backendResponse"] = backendResponse
        if (httpStatusCode != null) event["httpStatusCode"] = httpStatusCode
        if (role == FastLocationSyncService.ROLE_CLIENT_COMMON ||
            role == FastLocationSyncService.ROLE_CLIENT
        ) {
            ClientLocationEvents.sendSyncResult(event)
        } else {
            mainHandler.post { eventSink?.success(event) }
        }
    }

    private fun Location.verticalAccuracy(): Double =
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O &&
            hasVerticalAccuracy()
        ) {
            verticalAccuracyMeters.toDouble()
        } else {
            0.0
        }

    private fun Location.bearingValue(): Double =
        if (hasBearing()) bearing.toDouble() else 0.0

    private fun Location.bearingAccuracy(): Double =
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O &&
            hasBearingAccuracy()
        ) {
            bearingAccuracyDegrees.toDouble()
        } else {
            0.0
        }

    private fun Location.speedValue(): Double =
        if (hasSpeed()) speed.toDouble() else 0.0

    private fun Location.speedAccuracy(): Double =
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O &&
            hasSpeedAccuracy()
        ) {
            speedAccuracyMetersPerSecond.toDouble()
        } else {
            0.0
        }
}
