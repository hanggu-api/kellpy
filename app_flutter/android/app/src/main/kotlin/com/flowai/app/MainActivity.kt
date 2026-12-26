package com.flowai.app

import androidx.annotation.NonNull
import android.content.Intent
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.platform.ComposeView
import io.flutter.plugin.common.EventChannel
import com.amplifyframework.auth.AWSCredentials
import com.amplifyframework.auth.AWSCredentialsProvider
import com.amplifyframework.auth.AuthException
import com.amplifyframework.core.Consumer
import com.amplifyframework.ui.liveness.ui.FaceLivenessDetector
import com.amplifyframework.ui.liveness.ui.LivenessColorScheme

class MainActivity : FlutterFragmentActivity() {
    private var activeLivenessResult: MethodChannel.Result? = null
    private var activeLivenessView: ComposeView? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/face_liveness",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(android.os.Build.VERSION.SDK_INT >= 24)
                "start" -> startLiveness(call, result)
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/driver_location/events",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                DriverLocationEvents.setSink(events)
            }

            override fun onCancel(arguments: Any?) {
                DriverLocationEvents.setSink(null)
            }
        })
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/client_location/events",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                ClientLocationEvents.setSink(events)
            }

            override fun onCancel(arguments: Any?) {
                ClientLocationEvents.setSink(null)
            }
        })
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/driver_location",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> startDriverLocationService(call, result, FastLocationSyncService.ACTION_START)
                "updateMode" -> startDriverLocationService(
                    call,
                    result,
                    FastLocationSyncService.ACTION_UPDATE_MODE,
                )
                "startClientLocationSync" -> startClientLocationSync(
                    call,
                    result,
                    FastLocationSyncService.ACTION_START,
                )
                "updateClientLocationSync" -> startClientLocationSync(
                    call,
                    result,
                    FastLocationSyncService.ACTION_UPDATE_MODE,
                )
                "stopClientLocationSync" -> {
                    FastLocationSyncService.stopClientLocationSync(this)
                    result.success(null)
                }
                "stop" -> {
                    FastLocationSyncService.stopAllLocationTracking(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/guided_navigation/events",
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                DriverGuidedNavigationEvents.setSink(events)
            }

            override fun onCancel(arguments: Any?) {
                DriverGuidedNavigationEvents.setSink(null)
            }
        })
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.flowai.app/driver_guided_navigation",
            DriverGuidedNavigationPlatformViewFactory(this),
        )
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.flowai.app/guided_navigation",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> startGuidedNavigation(call, result)
                "startSimulation" -> startGuidedNavigationSimulation(call, result)
                "stopSimulation" -> {
                    DriverGuidedNavigationSession.stopSimulation()
                    result.success(null)
                }
                "stop" -> {
                    DriverGuidedNavigationSession.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startDriverLocationService(
        call: MethodCall,
        result: MethodChannel.Result,
        action: String,
    ) {
        val arguments = call.arguments as? Map<*, *>
        val activeTrip = arguments?.get("activeTrip") as? Boolean
        val intervalSeconds = (arguments?.get("intervalSeconds") as? Number)?.toInt()
        val apiBaseUrl = arguments?.get("apiBaseUrl") as? String
        val accessToken = arguments?.get("accessToken") as? String
        val role = arguments?.get("role") as? String ?: FastLocationSyncService.ROLE_PROVIDER
        val serviceId = arguments?.get("serviceId") as? String
        val apiUri = apiBaseUrl?.let(android.net.Uri::parse)
        if (activeTrip == null || intervalSeconds == null ||
            intervalSeconds !in 1..60 ||
            apiBaseUrl.isNullOrBlank() ||
            accessToken.isNullOrBlank() ||
            role !in setOf(
                FastLocationSyncService.ROLE_PROVIDER,
                FastLocationSyncService.ROLE_CLIENT,
            ) ||
            (role == FastLocationSyncService.ROLE_CLIENT &&
                (!activeTrip || serviceId.isNullOrBlank())) ||
            apiUri?.scheme != "https" ||
            apiUri?.host.isNullOrBlank()
        ) {
            result.error(
                "invalid_driver_location_arguments",
                "O modo, o intervalo ou a autenticação do rastreamento são inválidos.",
                null,
            )
            return
        }

        val fineGranted =
            checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        val coarseGranted =
            checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!fineGranted && !coarseGranted) {
            result.error(
                "location_permission_denied",
                "Permissão de localização necessária para iniciar o GPS.",
                null,
            )
            return
        }

        val serviceIntent = Intent(this, FastLocationSyncService::class.java).apply {
            this.action = action
            putExtra(FastLocationSyncService.EXTRA_ACTIVE_TRIP, activeTrip)
            putExtra(FastLocationSyncService.EXTRA_INTERVAL_SECONDS, intervalSeconds)
            putExtra(FastLocationSyncService.EXTRA_API_BASE_URL, apiBaseUrl)
            putExtra(FastLocationSyncService.EXTRA_ACCESS_TOKEN, accessToken)
            putExtra(FastLocationSyncService.EXTRA_ROLE, role)
            putExtra(FastLocationSyncService.EXTRA_SERVICE_ID, serviceId)
        }
        try {
            if (action == FastLocationSyncService.ACTION_START &&
                android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O
            ) {
                startForegroundService(serviceIntent)
            } else {
                startService(serviceIntent)
            }
            FastLocationSyncService.markTrackingRequested(role)
            result.success(null)
        } catch (error: SecurityException) {
            result.error(
                "location_service_denied",
                error.message ?: "O Android não permitiu iniciar o serviço de localização.",
                null,
            )
        } catch (error: IllegalStateException) {
            result.error(
                "location_service_unavailable",
                error.message ?: "O serviço de localização não pôde ser iniciado.",
                null,
            )
        }
    }

    private fun startClientLocationSync(
        call: MethodCall,
        result: MethodChannel.Result,
        action: String,
    ) {
        val arguments = call.arguments as? Map<*, *>
        val activeTrip = arguments?.get("activeTrip") as? Boolean
        val intervalSeconds = (arguments?.get("intervalSeconds") as? Number)?.toInt()
        val apiBaseUrl = arguments?.get("apiBaseUrl") as? String
        val apiUri = apiBaseUrl?.let(android.net.Uri::parse)
        if (activeTrip != false ||
            intervalSeconds != FastLocationSyncService.CLIENT_LOCATION_INITIAL_INTERVAL_SECONDS ||
            apiBaseUrl.isNullOrBlank() ||
            apiUri?.scheme != "https" ||
            apiUri?.host.isNullOrBlank()
        ) {
            result.error(
                "invalid_client_location_arguments",
                "A configuração da localização do cliente é inválida.",
                null,
            )
            return
        }

        val fineGranted =
            checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        val coarseGranted =
            checkSelfPermission(android.Manifest.permission.ACCESS_COARSE_LOCATION) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!fineGranted && !coarseGranted) {
            result.error(
                "location_permission_denied",
                "Permissão de localização necessária para sincronizar a posição do cliente.",
                null,
            )
            return
        }

        val serviceIntent = Intent(this, FastLocationSyncService::class.java).apply {
            this.action = action
            putExtra(FastLocationSyncService.EXTRA_ACTIVE_TRIP, false)
            putExtra(
                FastLocationSyncService.EXTRA_INTERVAL_SECONDS,
                FastLocationSyncService.CLIENT_LOCATION_INITIAL_INTERVAL_SECONDS,
            )
            putExtra(FastLocationSyncService.EXTRA_API_BASE_URL, apiBaseUrl)
            putExtra(FastLocationSyncService.EXTRA_ROLE, FastLocationSyncService.ROLE_CLIENT_COMMON)
        }
        try {
            if (action == FastLocationSyncService.ACTION_START &&
                android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O
            ) {
                startForegroundService(serviceIntent)
            } else {
                startService(serviceIntent)
            }
            FastLocationSyncService.markTrackingRequested(
                FastLocationSyncService.ROLE_CLIENT_COMMON,
            )
            result.success(null)
        } catch (error: SecurityException) {
            result.error(
                "location_service_denied",
                error.message ?: "O Android não permitiu iniciar o serviço de localização.",
                null,
            )
        } catch (error: IllegalStateException) {
            result.error(
                "location_service_unavailable",
                error.message ?: "O serviço de localização não pôde ser iniciado.",
                null,
            )
        }
    }

    private fun startGuidedNavigation(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? Map<*, *>
        val tripId = arguments?.get("tripId") as? String
        val stage = arguments?.get("stage") as? String
        val accessToken = arguments?.get("accessToken") as? String
        val originLatitude = (arguments?.get("originLatitude") as? Number)?.toDouble()
        val originLongitude = (arguments?.get("originLongitude") as? Number)?.toDouble()
        val destinationLatitude =
            (arguments?.get("destinationLatitude") as? Number)?.toDouble()
        val destinationLongitude =
            (arguments?.get("destinationLongitude") as? Number)?.toDouble()

        if (tripId.isNullOrBlank() ||
            (stage != "pickup" && stage != "destination") ||
            accessToken?.startsWith("pk.") != true ||
            originLatitude == null ||
            originLongitude == null ||
            destinationLatitude == null ||
            destinationLongitude == null
        ) {
            result.error(
                "invalid_arguments",
                "Os dados necessários para iniciar a navegação são inválidos.",
                null,
            )
            return
        }
        if (listOf(
                originLatitude,
                originLongitude,
                destinationLatitude,
                destinationLongitude,
            ).any { !it.isFinite() }
        ) {
            result.error(
                "invalid_coordinates",
                "As coordenadas da navegação são inválidas.",
                null,
            )
            return
        }
        if (originLatitude !in -90.0..90.0 ||
            destinationLatitude !in -90.0..90.0 ||
            originLongitude !in -180.0..180.0 ||
            destinationLongitude !in -180.0..180.0
        ) {
            result.error(
                "invalid_coordinates",
                "As coordenadas da navegação são inválidas.",
                null,
            )
            return
        }
        val started = DriverGuidedNavigationSession.start(
            activity = this,
            newRequest = DriverGuidedNavigationRequest(
                tripId = tripId,
                stage = stage,
                originLatitude = originLatitude,
                originLongitude = originLongitude,
                destinationLatitude = destinationLatitude,
                destinationLongitude = destinationLongitude,
                accessToken = accessToken,
            ),
        )
        if (started) result.success(true)
        else result.error(
            "navigation_busy",
            "Já existe uma navegação guiada aberta.",
            null,
        )
    }

    private fun startGuidedNavigationSimulation(call: MethodCall, result: MethodChannel.Result) {
        val speedKmh =
            ((call.arguments as? Map<*, *>)?.get("speedKmh") as? Number)?.toDouble()
        if (speedKmh == null || !speedKmh.isFinite() || speedKmh <= 0.0 || speedKmh > 300.0) {
            result.error(
                "invalid_simulation_speed",
                "A velocidade da simulação deve estar entre 0 e 300 km/h.",
                null,
            )
            return
        }

        if (DriverGuidedNavigationSession.startSimulation(speedKmh)) {
            result.success(true)
        } else {
            result.error(
                "simulation_not_ready",
                "A rota do Mapbox ainda não está pronta para simular.",
                null,
            )
        }
    }

    private fun startLiveness(call: MethodCall, result: MethodChannel.Result) {
        if (activeLivenessResult != null) {
            result.error("busy", "Já existe uma verificação em andamento", null)
            return
        }

        try {
            val sessionId = call.argument<String>("sessionId")?.takeIf(String::isNotBlank)
                ?: throw IllegalArgumentException("Sessao de liveness invalida")
            val credentials = credentialsFrom(call)
            activeLivenessResult = result

            val view = ComposeView(this).apply {
                setContent {
                    MaterialTheme(colorScheme = LivenessColorScheme.default()) {
                        FaceLivenessDetector(
                            sessionId = sessionId,
                            region = credentials.region,
                            credentialsProvider = credentials.provider,
                            onComplete = { finishLiveness(result, null) },
                            onError = { error ->
                                finishLiveness(result, error.message ?: "Verificacao facial nao concluida")
                            },
                        )
                    }
                }
            }
            activeLivenessView = view
            findViewById<ViewGroup>(android.R.id.content).addView(
                view,
                ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        } catch (e: Exception) {
            activeLivenessResult = null
            result.error("liveness_unavailable", e.message ?: "Liveness indisponivel", null)
        }
    }

    private fun credentialsFrom(call: MethodCall): NativeLivenessCredentials {
        val accessKeyId = call.argument<String>("accessKeyId")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Credencial temporaria ausente")
        val secretAccessKey = call.argument<String>("secretAccessKey")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Credencial temporaria ausente")
        val sessionToken = call.argument<String>("sessionToken")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Token temporario ausente")
        val region = call.argument<String>("region")?.takeIf(String::isNotBlank)
            ?: throw IllegalArgumentException("Regiao AWS ausente")
        val expiration = java.time.Instant.parse(
            call.argument<String>("expiration") ?: throw IllegalArgumentException("Expiracao ausente"),
        )
        if (!expiration.isAfter(java.time.Instant.now())) {
            throw IllegalArgumentException("Credenciais temporarias expiradas")
        }
        val credentials = AWSCredentials.createAWSCredentials(
            accessKeyId,
            secretAccessKey,
            sessionToken,
            expiration.epochSecond,
        ) ?: throw IllegalArgumentException("Credenciais temporarias invalidas")

        val provider = object : AWSCredentialsProvider<AWSCredentials> {
            override fun fetchAWSCredentials(
                onSuccess: Consumer<AWSCredentials>,
                onError: Consumer<AuthException>,
            ) {
                onSuccess.accept(credentials)
            }
        }
        return NativeLivenessCredentials(region, provider)
    }

    private fun finishLiveness(result: MethodChannel.Result, error: String?) {
        runOnUiThread {
            if (activeLivenessResult !== result) return@runOnUiThread
            activeLivenessResult = null
            activeLivenessView?.let { view ->
                (view.parent as? ViewGroup)?.removeView(view)
            }
            activeLivenessView = null
            if (error == null) result.success(null)
            else result.error("liveness_failed", error, null)
        }
    }

    override fun onDestroy() {
        DriverGuidedNavigationSession.detachActivity(this)
        activeLivenessView?.let { view ->
            (view.parent as? ViewGroup)?.removeView(view)
        }
        activeLivenessView = null
        activeLivenessResult?.error("cancelled", "Verificacao interrompida", null)
        activeLivenessResult = null
        super.onDestroy()
    }

    override fun onLowMemory() {
        super.onLowMemory()
        DriverGuidedNavigationSession.onLowMemory()
    }
}

private data class NativeLivenessCredentials(
    val region: String,
    val provider: AWSCredentialsProvider<AWSCredentials>,
)
