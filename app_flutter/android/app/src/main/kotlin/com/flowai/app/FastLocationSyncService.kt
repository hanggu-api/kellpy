package com.flowai.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.core.app.NotificationCompat
import com.it_nomads.fluttersecurestorage.FlutterSecureStorage
import com.it_nomads.fluttersecurestorage.FlutterSecureStorageConfig
import com.it_nomads.fluttersecurestorage.SecurePreferencesCallback
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import org.json.JSONException
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import java.util.concurrent.atomic.AtomicLong

class FastLocationSyncService : Service() {
    private val fusedLocationClient by lazy {
        LocationServices.getFusedLocationProviderClient(this)
    }
    private val mainHandler = Handler(Looper.getMainLooper())
    private val syncExecutor = Executors.newSingleThreadExecutor()
    private val syncLock = Any()
    private val sequence = AtomicLong()
    private val streamId = UUID.randomUUID().toString()
    private var sessionGeneration = 0L
    @Volatile private var currentSession: LocationSyncSession? = null
    private lateinit var precisionFilter: LocationPrecisionFilter
    private val secureAuthTokenStorage by lazy {
        FlutterSecureStorage(applicationContext)
    }
    private var requestGeneration = 0
    private var trackingStarted = false
    private var isActiveTrip = false
    private var currentIntervalSeconds = DEFAULT_INTERVAL_SECONDS
    private var secureAuthTokenStorageInitialized = false
    @Volatile private var trackingRole = ROLE_PROVIDER
    private var pendingSync: LocationSample? = null
    private var syncWorkerRunning = false
    private var retryScheduled = false
    private var retryAttempt = 0
    private var lastFilterDiagnosticAtMillis = 0L
    private var lastFilterDiagnosticReason: LocationFilterRejection? = null
    @Volatile private var serviceDestroyed = false

    private data class LocationSyncSession(
        val generation: Long,
        val role: String,
        val serviceId: String?,
        val apiBaseUrl: String,
        val accessToken: String?,
        val activeTrip: Boolean,
        val streamId: String,
    )

    private data class LocationSample(
        val location: Location,
        val sequence: Long,
        val session: LocationSyncSession,
    )

    private data class SyncAttempt(
        val accepted: Boolean,
        val locationStatePersisted: Boolean,
        val retryable: Boolean,
        val error: String? = null,
        val nativeSyncIntervalSeconds: Int? = null,
        val sentPayload: String? = null,
        val backendResponse: String? = null,
        val httpStatusCode: Int? = null,
        val stopService: Boolean = false,
    )

    private val retrySyncRunnable = Runnable {
        val shouldStart = synchronized(syncLock) {
            retryScheduled = false
            val pending = pendingSync
            if (serviceDestroyed || syncWorkerRunning || pending == null) {
                false
            } else if (!isCurrentSession(pending.session)) {
                pendingSync = null
                false
            } else {
                syncWorkerRunning = true
                true
            }
        }
        if (shouldStart) syncExecutor.execute(::drainSyncQueue)
    }

    private val locationCallback = object : LocationCallback() {
        override fun onLocationResult(result: LocationResult) {
            val rawLocation = result.lastLocation ?: return
            val session = currentSession ?: return
            when (val filtered = precisionFilter.filter(rawLocation, session.role)) {
                is LocationFilterResult.Accepted -> {
                    lastFilterDiagnosticReason = null
                    if (session.role != ROLE_CLIENT_COMMON) {
                        DriverLocationEvents.sendLocation(filtered.location)
                    }
                    enqueueLocationSync(filtered.location, session)
                }
                is LocationFilterResult.Rejected ->
                    reportFilteredLocation(rawLocation, session, filtered.reason)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        val allowMockLocations =
            applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        precisionFilter = LocationPrecisionFilter(allowMockLocations)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val activeTrip = intent?.getBooleanExtra(EXTRA_ACTIVE_TRIP, false) ?: false
        val intervalSeconds = intent?.getIntExtra(
            EXTRA_INTERVAL_SECONDS,
            DEFAULT_INTERVAL_SECONDS,
        ) ?: DEFAULT_INTERVAL_SECONDS
        val baseUrl = intent?.getStringExtra(EXTRA_API_BASE_URL)
        val token = intent?.getStringExtra(EXTRA_ACCESS_TOKEN)
        val role = intent?.getStringExtra(EXTRA_ROLE) ?: ROLE_PROVIDER
        val serviceId = intent?.getStringExtra(EXTRA_SERVICE_ID)
        val normalizedBaseUrl = baseUrl?.trimEnd('/')
        val normalizedToken = token?.takeIf(String::isNotBlank)
        val validRoleConfiguration = when (role) {
            ROLE_PROVIDER -> !token.isNullOrBlank()
            ROLE_CLIENT -> !token.isNullOrBlank() && activeTrip && !serviceId.isNullOrBlank()
            ROLE_CLIENT_COMMON -> token == null && !activeTrip && serviceId.isNullOrBlank()
            else -> false
        }
        if (intent == null ||
            intervalSeconds !in MIN_INTERVAL_SECONDS..MAX_INTERVAL_SECONDS ||
            !isValidApiBaseUrl(baseUrl) ||
            !validRoleConfiguration
        ) {
            sendLocationError(
                "invalid_location_sync_arguments",
                "A autenticação ou configuração do serviço de localização é inválida.",
                role,
            )
            stopSelf(startId)
            return START_NOT_STICKY
        }

        serviceDestroyed = false
        val previousSession = currentSession
        val modeChanged = previousSession == null ||
            previousSession.role != role ||
            previousSession.serviceId != serviceId ||
            previousSession.apiBaseUrl != normalizedBaseUrl ||
            previousSession.accessToken != normalizedToken ||
            previousSession.activeTrip != activeTrip
        if (modeChanged) {
            precisionFilter.reset()
            lastFilterDiagnosticAtMillis = 0L
            lastFilterDiagnosticReason = null
            mainHandler.removeCallbacks(retrySyncRunnable)
            synchronized(syncLock) {
                pendingSync = null
                retryScheduled = false
            }
            retryAttempt = 0
        }
        val session = if (modeChanged) {
            LocationSyncSession(
                generation = ++sessionGeneration,
                role = role,
                serviceId = serviceId,
                apiBaseUrl = requireNotNull(normalizedBaseUrl),
                accessToken = normalizedToken,
                activeTrip = activeTrip,
                streamId = streamId,
            )
        } else {
            requireNotNull(previousSession)
        }
        currentSession = session
        trackingRole = role
        activeTrackingRole = role
        when (intent.action) {
            ACTION_START -> {
                if (!startForegroundForLocation()) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                updateLocationRequest(activeTrip, intervalSeconds)
            }
            ACTION_UPDATE_MODE -> {
                if (!startForegroundForLocation()) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                updateLocationRequest(activeTrip, intervalSeconds)
            }
            else -> {
                stopSelf(startId)
                return START_NOT_STICKY
            }
        }
        return START_NOT_STICKY
    }

    private fun isValidApiBaseUrl(value: String?): Boolean {
        if (value.isNullOrBlank()) return false
        val uri = Uri.parse(value)
        return uri.scheme == "https" && !uri.host.isNullOrBlank()
    }

    private fun startForegroundForLocation(): Boolean {
        return try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (error: SecurityException) {
            sendLocationError(
                "location_permission_denied",
                error.message ?: "A permissão de localização não está disponível.",
            )
            false
        }
    }

    private fun sendLocationError(
        code: String,
        message: String,
        role: String = trackingRole,
    ) {
        if (role == ROLE_CLIENT_COMMON) {
            ClientLocationEvents.sendError(code, message)
        } else {
            DriverLocationEvents.sendError(code, message)
        }
    }

    private fun updateLocationRequest(activeTrip: Boolean, intervalSeconds: Int) {
        if (!hasLocationPermission()) {
            sendLocationError(
                "location_permission_denied",
                "Permissão de localização necessária para rastrear a viagem.",
            )
            stopSelf()
            return
        }

        isActiveTrip = activeTrip
        currentIntervalSeconds = intervalSeconds.coerceIn(
            MIN_INTERVAL_SECONDS,
            MAX_INTERVAL_SECONDS,
        )
        if (trackingStarted) {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(NOTIFICATION_ID, buildNotification())
        }
        val generation = ++requestGeneration
        fusedLocationClient.removeLocationUpdates(locationCallback)
            .addOnCompleteListener {
                if (generation != requestGeneration || !hasLocationPermission()) return@addOnCompleteListener
                val locationRequest = LocationRequest.Builder(
                    Priority.PRIORITY_HIGH_ACCURACY,
                    currentIntervalSeconds * 1_000L,
                )
                    .setMinUpdateIntervalMillis(currentIntervalSeconds * 1_000L)
                    .setMinUpdateDistanceMeters(0f)
                    .setWaitForAccurateLocation(true)
                    .build()

                try {
                    fusedLocationClient.requestLocationUpdates(
                        locationRequest,
                        locationCallback,
                        Looper.getMainLooper(),
                    ).addOnSuccessListener {
                        if (generation == requestGeneration) trackingStarted = true
                    }.addOnFailureListener { error ->
                        if (generation == requestGeneration) {
                            sendLocationError(
                                "location_updates_failed",
                                error.message ?: "Não foi possível iniciar as atualizações de GPS.",
                            )
                        }
                    }
                } catch (error: SecurityException) {
                    sendLocationError(
                        "location_permission_denied",
                        error.message ?: "Permissão de localização necessária para rastrear.",
                    )
                    stopSelf()
                }
            }
    }

    private fun enqueueLocationSync(
        location: Location,
        session: LocationSyncSession,
    ) {
        if (serviceDestroyed) return
        val sample = LocationSample(
            Location(location),
            sequence.incrementAndGet(),
            session,
        )
        val shouldStart = synchronized(syncLock) {
            pendingSync = sample
            if (syncWorkerRunning || retryScheduled) {
                false
            } else {
                syncWorkerRunning = true
                true
            }
        }
        if (shouldStart) syncExecutor.execute(::drainSyncQueue)
    }

    private fun reportFilteredLocation(
        location: Location,
        session: LocationSyncSession,
        reason: LocationFilterRejection,
    ) {
        val now = SystemClock.elapsedRealtime()
        if (lastFilterDiagnosticReason == reason &&
            now - lastFilterDiagnosticAtMillis < FILTER_DIAGNOSTIC_INTERVAL_MILLIS
        ) {
            return
        }
        lastFilterDiagnosticAtMillis = now
        lastFilterDiagnosticReason = reason
        Log.w(TAG, "GPS sample filtered: role=${session.role} reason=${reason.name}")
        DriverLocationEvents.sendLocationFilterRejection(
            session.role,
            location.time,
            reason.message,
        )
    }

    private fun drainSyncQueue() {
        while (!serviceDestroyed) {
            val sample = synchronized(syncLock) {
                val next = pendingSync
                pendingSync = null
                if (next == null) syncWorkerRunning = false
                next
            } ?: return

            if (!isCurrentSession(sample.session)) continue
            val attempt = syncLocation(sample)
            if (!isCurrentSession(sample.session)) continue

            attempt.nativeSyncIntervalSeconds?.let {
                applyServerInterval(it, sample.session)
            }
            DriverLocationEvents.sendSyncResult(
                role = sample.session.role,
                timestamp = sample.location.time,
                accepted = attempt.accepted,
                locationStatePersisted = attempt.locationStatePersisted,
                retryable = attempt.retryable,
                error = attempt.error,
                nativeSyncIntervalSeconds = attempt.nativeSyncIntervalSeconds,
                sentPayload = attempt.sentPayload,
                backendResponse = attempt.backendResponse,
                httpStatusCode = attempt.httpStatusCode,
            )
            if (attempt.error != null) {
                Log.w(
                    TAG,
                    "Location sync not confirmed accepted=${attempt.accepted} " +
                        "persisted=${attempt.locationStatePersisted} retryable=${attempt.retryable}",
                )
            }
            if (attempt.stopService) {
                Log.i(TAG, "Stopping client location service after ride authorization ended")
                mainHandler.post { stopSelf() }
                return
            }

            if (attempt.accepted && attempt.locationStatePersisted) {
                retryAttempt = 0
            } else if (attempt.retryable) {
                scheduleSyncRetry(sample)
                return
            }
        }
        synchronized(syncLock) { syncWorkerRunning = false }
    }

    private fun syncLocation(sample: LocationSample): SyncAttempt {
        val payload = try {
            locationPayload(sample)
        } catch (error: JSONException) {
            return SyncAttempt(
                accepted = false,
                locationStatePersisted = false,
                retryable = false,
                error = "Não foi possível preparar o payload da localização.",
            )
        }
        return try {
            sendLocation(payload, sample.session)
        } catch (error: IOException) {
            SyncAttempt(
                accepted = false,
                locationStatePersisted = false,
                retryable = true,
                error = error.message ?: "Falha de rede ao enviar a localização.",
                sentPayload = payload,
            )
        } catch (error: IllegalArgumentException) {
            SyncAttempt(
                accepted = false,
                locationStatePersisted = false,
                retryable = false,
                error = error.message
                    ?: "Configuração inválida para sincronizar a localização.",
                sentPayload = payload,
            )
        }
    }

    @Throws(IOException::class, IllegalArgumentException::class)
    private fun sendLocation(
        payload: String,
        session: LocationSyncSession,
    ): SyncAttempt {
        val token = if (session.role == ROLE_CLIENT_COMMON) {
            readSecureAuthToken()
        } else {
            session.accessToken
        }
        if (!isCurrentSession(session)) {
            return SyncAttempt(
                accepted = false,
                locationStatePersisted = false,
                retryable = false,
            )
        }
        if (token.isNullOrBlank()) {
            return SyncAttempt(
                accepted = false,
                locationStatePersisted = false,
                retryable = true,
                error = "A sessão do cliente ainda não está disponível no armazenamento seguro.",
                sentPayload = payload,
            )
        }
        val endpoint = when (session.role) {
            ROLE_CLIENT -> {
                val serviceId = session.serviceId
                    ?: throw IllegalArgumentException("A corrida do passageiro não está disponível.")
                "${session.apiBaseUrl}/services/${Uri.encode(serviceId)}/locations"
            }
            ROLE_CLIENT_COMMON -> "${session.apiBaseUrl}/users/me/location"
            else -> "${session.apiBaseUrl}/providers/location"
        }
        val connection = URL(endpoint).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = NETWORK_TIMEOUT_MILLIS
            connection.readTimeout = NETWORK_TIMEOUT_MILLIS
            connection.doOutput = true
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Authorization", "Bearer $token")

            connection.outputStream.use { output ->
                output.write(payload.toByteArray(Charsets.UTF_8))
            }

            val statusCode = connection.responseCode
            val responseStream = if (statusCode in 200..299) {
                connection.inputStream
            } else {
                connection.errorStream
            }
            val responseBody = responseStream
                ?.bufferedReader(Charsets.UTF_8)
                ?.use { it.readText() }
                .orEmpty()
            if (statusCode !in 200..299) {
                val defaultError = "O servidor recusou a localização (HTTP $statusCode)."
                val errorBody = if (responseBody.isEmpty()) {
                    defaultError
                } else {
                    try {
                        JSONObject(responseBody).optString("error").takeIf { it.isNotBlank() }
                            ?: defaultError
                    } catch (_: JSONException) {
                        defaultError
                    }
                }
                return SyncAttempt(
                    accepted = false,
                    locationStatePersisted = false,
                    retryable = !((session.role == ROLE_CLIENT ||
                        session.role == ROLE_CLIENT_COMMON) &&
                        statusCode in 400..499 && statusCode != 429),
                    error = errorBody,
                    sentPayload = payload,
                    backendResponse = responseBody.takeIf { it.isNotEmpty() },
                    httpStatusCode = statusCode,
                    stopService = (session.role == ROLE_CLIENT ||
                        session.role == ROLE_CLIENT_COMMON) &&
                        statusCode in 400..499 && statusCode != 429,
                )
            }

            val response = try {
                JSONObject(responseBody)
            } catch (error: JSONException) {
                return SyncAttempt(
                    accepted = false,
                    locationStatePersisted = false,
                    retryable = true,
                    error = "Resposta inválida do servidor ao sincronizar a localização.",
                    sentPayload = payload,
                    backendResponse = responseBody.takeIf { it.isNotEmpty() },
                    httpStatusCode = statusCode,
                )
            }
            if (session.role == ROLE_CLIENT_COMMON) {
                val accepted = response.optBoolean("accepted", false)
                val persisted = accepted && response.optBoolean("updated", true)
                return SyncAttempt(
                    accepted = accepted,
                    locationStatePersisted = persisted,
                    retryable = !accepted,
                    error = if (accepted) {
                        null
                    } else {
                        "O servidor não confirmou a localização do cliente."
                    },
                    nativeSyncIntervalSeconds = if (accepted) {
                        CLIENT_LOCATION_SYNC_INTERVAL_SECONDS
                    } else {
                        CLIENT_LOCATION_INITIAL_INTERVAL_SECONDS
                    },
                    sentPayload = payload,
                    backendResponse = responseBody,
                    httpStatusCode = statusCode,
                )
            }
            if (session.role == ROLE_CLIENT) {
                val accepted = response.optBoolean("liveUpdates", false)
                val persisted = response.optInt("stored", 0) > 0
                val interval = response.optInt("recommendedIntervalSeconds", 5)
                    .takeIf { it in MIN_INTERVAL_SECONDS..MAX_INTERVAL_SECONDS }
                return SyncAttempt(
                    accepted = accepted,
                    locationStatePersisted = persisted || accepted,
                    retryable = !accepted,
                    error = if (accepted) {
                        null
                    } else {
                        "O servidor não confirmou o envio da localização do passageiro."
                    },
                    nativeSyncIntervalSeconds = interval,
                    sentPayload = payload,
                    backendResponse = responseBody,
                    httpStatusCode = statusCode,
                )
            }
            val accepted = response.optBoolean("locationSyncAccepted", false)
            val persisted = response.optBoolean("locationStatePersisted", false)
            val frozen = response.optBoolean("locationFrozen", false)
            val interval = response.optInt("nativeSyncIntervalSeconds", -1)
                .takeIf { it in MIN_INTERVAL_SECONDS..MAX_INTERVAL_SECONDS }
            val error = when {
                frozen -> "O servidor congelou a localização desta corrida."
                !accepted -> "O servidor não aceitou a localização."
                !persisted -> "O servidor ainda não confirmou a persistência da localização."
                else -> null
            }
            return SyncAttempt(
                accepted = accepted,
                locationStatePersisted = persisted,
                retryable = !frozen && (!accepted || !persisted),
                error = error,
                nativeSyncIntervalSeconds = interval,
                sentPayload = payload,
                backendResponse = responseBody,
                httpStatusCode = statusCode,
            )
        } finally {
            connection.disconnect()
        }
    }

    private fun locationPayload(sample: LocationSample): String {
        val location = sample.location
        val capturedAt = SimpleDateFormat(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            Locale.US,
        ).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(Date(location.time))
        val payload = JSONObject()
            .put("lat", location.latitude)
            .put("lng", location.longitude)
            .put("capturedAt", capturedAt)
            .put("accuracyM", location.accuracy.toDouble())
        if (sample.session.role != ROLE_CLIENT_COMMON) {
            payload.put("sequence", sample.sequence)
                .put("streamId", sample.session.streamId)
            if (location.hasSpeed()) payload.put("speedMps", location.speed.toDouble())
            if (location.hasBearing()) payload.put("headingDeg", location.bearing.toDouble())
        }
        return if (sample.session.role == ROLE_CLIENT) {
            payload.put("id", "${sample.session.streamId}:${sample.sequence}")
            JSONObject().put("points", JSONArray().put(payload)).toString()
        } else {
            payload.toString()
        }
    }

    private fun scheduleSyncRetry(sample: LocationSample) {
        val delayMillis = synchronized(syncLock) {
            if (serviceDestroyed || !isCurrentSession(sample.session)) {
                syncWorkerRunning = false
                return
            }
            val pending = pendingSync
            if (pending == null ||
                pending.session.generation != sample.session.generation ||
                pending.sequence < sample.sequence
            ) {
                pendingSync = sample
            }
            syncWorkerRunning = false
            if (retryScheduled) return
            retryScheduled = true
            val delay = if (sample.session.role == ROLE_CLIENT_COMMON) {
                CLIENT_LOCATION_RETRY_INTERVAL_MILLIS
            } else {
                minOf(1_000L shl retryAttempt.coerceAtMost(4), MAX_RETRY_DELAY_MILLIS)
            }
            if (sample.session.role != ROLE_CLIENT_COMMON) retryAttempt++
            delay
        }
        Log.w(TAG, "Location sync request failed; retry scheduled after ${delayMillis}ms")
        mainHandler.postDelayed(retrySyncRunnable, delayMillis)
    }

    private fun applyServerInterval(
        intervalSeconds: Int,
        session: LocationSyncSession,
    ) {
        mainHandler.post {
            if (serviceDestroyed ||
                !isCurrentSession(session) ||
                intervalSeconds == currentIntervalSeconds
            ) {
                return@post
            }
            updateLocationRequest(
                activeTrip = session.activeTrip,
                intervalSeconds = intervalSeconds,
            )
        }
    }

    private fun isCurrentSession(session: LocationSyncSession): Boolean =
        !serviceDestroyed && currentSession?.generation == session.generation

    private fun readSecureAuthToken(): String? {
        val storage = secureAuthTokenStorage
        if (!secureAuthTokenStorageInitialized) {
            val initialization = CountDownLatch(1)
            val initializationError = AtomicReference<Exception?>()
            storage.initialize(
                FlutterSecureStorageConfig(mapOf("resetOnError" to "true")),
                object : SecurePreferencesCallback<Void> {
                    override fun onSuccess(result: Void?) {
                        initialization.countDown()
                    }

                    override fun onError(e: Exception) {
                        initializationError.set(e)
                        initialization.countDown()
                    }
                },
            )
            awaitSecureStorage(initialization, "inicialização")
            initializationError.get()?.let {
                throw IOException("Não foi possível inicializar o armazenamento seguro.", it)
            }
            secureAuthTokenStorageInitialized = true
        }

        val read = CountDownLatch(1)
        val token = AtomicReference<String?>()
        val readError = AtomicReference<Exception?>()
        storage.read(
            storage.addPrefixToKey(AUTH_TOKEN_KEY),
            object : SecurePreferencesCallback<String> {
                override fun onSuccess(result: String?) {
                    token.set(result)
                    read.countDown()
                }

                override fun onError(e: Exception) {
                    readError.set(e)
                    read.countDown()
                }
            },
        )
        awaitSecureStorage(read, "leitura")
        readError.get()?.let {
            throw IOException("Não foi possível ler a sessão do armazenamento seguro.", it)
        }
        return token.get()
    }

    private fun awaitSecureStorage(latch: CountDownLatch, operation: String) {
        try {
            if (!latch.await(SECURE_STORAGE_TIMEOUT_MILLIS, TimeUnit.MILLISECONDS)) {
                throw IOException("O tempo limite da $operation do armazenamento seguro foi excedido.")
            }
        } catch (error: InterruptedException) {
            Thread.currentThread().interrupt()
            throw IOException("A $operation do armazenamento seguro foi interrompida.", error)
        }
    }

    private fun stopLocationUpdates() {
        requestGeneration++
        trackingStarted = false
        fusedLocationClient.removeLocationUpdates(locationCallback)
    }

    private fun hasLocationPermission(): Boolean {
        val fineGranted =
            checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        val coarseGranted =
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        return fineGranted || coarseGranted
    }

    private fun buildNotification(): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_notification)
            .setContentTitle(
                if (trackingRole == ROLE_CLIENT_COMMON) {
                    "Atualizando localização para serviços próximos"
                } else if (trackingRole == ROLE_CLIENT) {
                    "Compartilhando localização com o motorista"
                } else {
                    "Localização do motorista ativa"
                },
            )
            .setContentText(
                if (trackingRole == ROLE_CLIENT_COMMON) {
                    "Sua localização é atualizada enquanto o app está aberto."
                } else if (trackingRole == ROLE_CLIENT) {
                    "Sua localização está sendo enviada durante esta corrida."
                } else if (isActiveTrip) {
                    "O GPS está atualizando sua posição durante a viagem."
                } else {
                    "O GPS está atualizando sua posição enquanto você está online."
                },
            )
            .setContentIntent(pendingIntent)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            "Sincronização de localização",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Indica quando a localização está sendo sincronizada pelo aplicativo."
            setShowBadge(false)
        }
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .createNotificationChannel(channel)
    }

    override fun onDestroy() {
        serviceDestroyed = true
        precisionFilter.reset()
        currentSession = null
        if (activeTrackingRole == trackingRole) activeTrackingRole = null
        mainHandler.removeCallbacks(retrySyncRunnable)
        synchronized(syncLock) {
            pendingSync = null
            retryScheduled = false
        }
        trackingRole = ROLE_PROVIDER
        syncExecutor.shutdownNow()
        stopLocationUpdates()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val ACTION_START = "com.flowai.app.driver_location.START"
        const val ACTION_UPDATE_MODE = "com.flowai.app.driver_location.UPDATE_MODE"
        const val EXTRA_ACTIVE_TRIP = "activeTrip"
        const val EXTRA_INTERVAL_SECONDS = "intervalSeconds"
        const val EXTRA_API_BASE_URL = "apiBaseUrl"
        const val EXTRA_ACCESS_TOKEN = "accessToken"
        const val EXTRA_ROLE = "role"
        const val EXTRA_SERVICE_ID = "serviceId"
        const val ROLE_PROVIDER = "PROVIDER"
        const val ROLE_CLIENT = "CLIENT"
        const val ROLE_CLIENT_COMMON = "CLIENT_COMMON"
        const val CLIENT_LOCATION_INITIAL_INTERVAL_SECONDS = 5
        const val CLIENT_LOCATION_SYNC_INTERVAL_SECONDS = 60

        @Volatile private var activeTrackingRole: String? = null
        @Volatile private var requestedTrackingRole: String? = null

        fun markTrackingRequested(role: String) {
            requestedTrackingRole = role
        }

        fun stopClientLocationSync(context: Context) {
            val requestedRole = requestedTrackingRole
            if (requestedRole == ROLE_CLIENT_COMMON ||
                (requestedRole == null && activeTrackingRole == ROLE_CLIENT_COMMON)
            ) {
                context.stopService(Intent(context, FastLocationSyncService::class.java))
                requestedTrackingRole = null
            }
        }

        fun stopAllLocationTracking(context: Context) {
            context.stopService(Intent(context, FastLocationSyncService::class.java))
            requestedTrackingRole = null
        }

        private const val TAG = "DriverLocationSync"
        private const val NOTIFICATION_CHANNEL_ID = "driver_location"
        private const val NOTIFICATION_ID = 7310
        private const val DEFAULT_INTERVAL_SECONDS = 10
        private const val IDLE_INTERVAL_SECONDS = 10
        private const val MIN_INTERVAL_SECONDS = 1
        private const val MAX_INTERVAL_SECONDS = 60
        private const val NETWORK_TIMEOUT_MILLIS = 8_000
        private const val SECURE_STORAGE_TIMEOUT_MILLIS = 5_000L
        private const val CLIENT_LOCATION_RETRY_INTERVAL_MILLIS = 5_000L
        private const val FILTER_DIAGNOSTIC_INTERVAL_MILLIS = 15_000L
        private const val MAX_RETRY_DELAY_MILLIS = 15_000L
        private const val AUTH_TOKEN_KEY = "cloudflare_auth_token"
    }
}
