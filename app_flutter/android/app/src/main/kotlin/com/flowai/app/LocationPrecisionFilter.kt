package com.flowai.app

import android.location.Location
import android.os.Build
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

internal sealed interface LocationFilterResult {
    data class Accepted(val location: Location) : LocationFilterResult

    data class Rejected(val reason: LocationFilterRejection) : LocationFilterResult
}

internal enum class LocationFilterRejection(val message: String) {
    MOCK_LOCATION("Localização simulada bloqueada."),
    ACCURACY_LIMIT("Precisão do GPS insuficiente para sincronizar."),
    INVALID_LOCATION("A leitura do GPS é inválida."),
    OUT_OF_ORDER("A leitura do GPS chegou fora de ordem."),
}

internal class LocationPrecisionFilter(
    private val allowMockLocations: Boolean,
) {
    private var varianceMetersSquared = -1.0
    private var lastTimestampMillis = 0L
    private var latitude = 0.0
    private var longitude = 0.0
    private var lastValidBearing: Float? = null

    fun filter(raw: Location, role: String): LocationFilterResult {
        if (!allowMockLocations && isMockLocation(raw)) {
            return LocationFilterResult.Rejected(
                LocationFilterRejection.MOCK_LOCATION,
            )
        }

        val isDriver = role == FastLocationSyncService.ROLE_PROVIDER
        val maxAccuracyMeters = when (role) {
            FastLocationSyncService.ROLE_PROVIDER -> DRIVER_MAX_ACCURACY_METERS
            FastLocationSyncService.ROLE_CLIENT -> PASSENGER_MAX_ACCURACY_METERS
            FastLocationSyncService.ROLE_CLIENT_COMMON -> COMMON_CLIENT_MAX_ACCURACY_METERS
            else -> return LocationFilterResult.Rejected(
                LocationFilterRejection.INVALID_LOCATION,
            )
        }
        if (!raw.accuracy.isFinite() ||
            raw.accuracy <= 0f ||
            raw.accuracy > maxAccuracyMeters
        ) {
            return LocationFilterResult.Rejected(
                LocationFilterRejection.ACCURACY_LIMIT,
            )
        }
        if (!raw.latitude.isFinite() ||
            raw.latitude !in -90.0..90.0 ||
            !raw.longitude.isFinite() ||
            raw.longitude !in -180.0..180.0 ||
            raw.time <= 0L
        ) {
            return LocationFilterResult.Rejected(
                LocationFilterRejection.INVALID_LOCATION,
            )
        }

        if (!isDriver) {
            return LocationFilterResult.Accepted(Location(raw))
        }

        if (varianceMetersSquared >= 0.0 &&
            raw.time <= lastTimestampMillis
        ) {
            return LocationFilterResult.Rejected(
                LocationFilterRejection.OUT_OF_ORDER,
            )
        }

        val timeSinceLastFixMillis = raw.time - lastTimestampMillis
        if (varianceMetersSquared < 0.0 ||
            timeSinceLastFixMillis > FILTER_RESET_INTERVAL_MILLIS
        ) {
            resetPosition(raw)
            lastValidBearing = null
        } else {
            updatePosition(raw, timeSinceLastFixMillis)
        }

        val cleanSpeed = reliableSpeed(raw)
        updateBearing(raw, cleanSpeed)
        return LocationFilterResult.Accepted(
            buildCleanLocation(raw, cleanSpeed),
        )
    }

    fun reset() {
        varianceMetersSquared = -1.0
        lastTimestampMillis = 0L
        latitude = 0.0
        longitude = 0.0
        lastValidBearing = null
    }

    private fun resetPosition(raw: Location) {
        latitude = raw.latitude
        longitude = raw.longitude
        varianceMetersSquared = raw.accuracy.toDouble() * raw.accuracy
        lastTimestampMillis = raw.time
    }

    private fun updatePosition(raw: Location, timeSinceLastFixMillis: Long) {
        val elapsedSeconds = timeSinceLastFixMillis / 1_000.0
        varianceMetersSquared += elapsedSeconds * PROCESS_NOISE_METERS_PER_SECOND *
            PROCESS_NOISE_METERS_PER_SECOND
        lastTimestampMillis = raw.time

        val measurementVariance = raw.accuracy.toDouble() * raw.accuracy
        val kalmanGain = varianceMetersSquared /
            (varianceMetersSquared + measurementVariance)
        latitude += kalmanGain * (raw.latitude - latitude)
        longitude += kalmanGain * (raw.longitude - longitude)
        varianceMetersSquared *= 1.0 - kalmanGain
    }

    private fun reliableSpeed(raw: Location): Float =
        if (raw.hasSpeed() &&
            raw.speed.isFinite() &&
            raw.speed >= MIN_REPORTED_SPEED_METERS_PER_SECOND
        ) {
            raw.speed
        } else {
            0f
        }

    private fun updateBearing(raw: Location, cleanSpeed: Float) {
        if (!raw.hasBearing() ||
            !raw.bearing.isFinite() ||
            raw.bearing < 0f ||
            raw.bearing >= 360f ||
            cleanSpeed <= MIN_BEARING_SPEED_METERS_PER_SECOND
        ) {
            return
        }
        val previousBearing = lastValidBearing
        lastValidBearing = if (previousBearing == null) {
            raw.bearing
        } else {
            smoothBearing(previousBearing, raw.bearing)
        }
    }

    private fun buildCleanLocation(raw: Location, cleanSpeed: Float): Location =
        Location(raw).apply {
            latitude = this@LocationPrecisionFilter.latitude
            longitude = this@LocationPrecisionFilter.longitude
            accuracy = sqrt(varianceMetersSquared).toFloat()
            speed = cleanSpeed
            bearing = lastValidBearing ?: 0f
        }

    private fun smoothBearing(oldDegrees: Float, newDegrees: Float): Float {
        val oldRadians = Math.toRadians(oldDegrees.toDouble())
        val newRadians = Math.toRadians(newDegrees.toDouble())
        val x = (1.0 - BEARING_SMOOTHING_FACTOR) * cos(oldRadians) +
            BEARING_SMOOTHING_FACTOR * cos(newRadians)
        val y = (1.0 - BEARING_SMOOTHING_FACTOR) * sin(oldRadians) +
            BEARING_SMOOTHING_FACTOR * sin(newRadians)
        return ((Math.toDegrees(atan2(y, x)).toFloat() + 360f) % 360f)
    }

    @Suppress("DEPRECATION")
    private fun isMockLocation(location: Location): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            location.isMock
        } else {
            location.isFromMockProvider
        }

    private companion object {
        const val DRIVER_MAX_ACCURACY_METERS = 25f
        const val PASSENGER_MAX_ACCURACY_METERS = 35f
        const val COMMON_CLIENT_MAX_ACCURACY_METERS = 100f
        const val MIN_REPORTED_SPEED_METERS_PER_SECOND = 0.8f
        const val MIN_BEARING_SPEED_METERS_PER_SECOND = 1.5f
        const val PROCESS_NOISE_METERS_PER_SECOND = 3.0
        const val BEARING_SMOOTHING_FACTOR = 0.7
        const val FILTER_RESET_INTERVAL_MILLIS = 10_000L
    }
}
