package com.flowai.app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.view.LayoutInflater
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ProgressBar
import androidx.core.content.ContextCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.setViewTreeLifecycleOwner
import com.mapbox.navigation.base.ExperimentalPreviewMapboxNavigationAPI
import com.mapbox.api.directions.v5.models.RouteOptions
import com.mapbox.common.MapboxOptions
import com.mapbox.common.location.Location
import com.mapbox.geojson.Point
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.Style
import com.mapbox.maps.MapView
import com.mapbox.maps.plugin.animation.camera
import com.mapbox.maps.plugin.locationcomponent.createDefault2DPuck
import com.mapbox.maps.plugin.locationcomponent.location
import com.mapbox.navigation.base.extensions.applyDefaultNavigationOptions
import com.mapbox.navigation.base.formatter.DistanceFormatterOptions
import com.mapbox.navigation.base.options.NavigationOptions
import com.mapbox.navigation.base.route.NavigationRoute
import com.mapbox.navigation.base.route.NavigationRouterCallback
import com.mapbox.navigation.base.route.RouterFailure
import com.mapbox.navigation.base.trip.model.RouteProgress
import com.mapbox.navigation.base.trip.model.RouteProgressState
import com.mapbox.navigation.core.MapboxNavigation
import com.mapbox.navigation.core.directions.session.RoutesObserver
import com.mapbox.navigation.core.formatter.MapboxDistanceFormatter
import com.mapbox.navigation.core.lifecycle.MapboxNavigationApp
import com.mapbox.navigation.core.replay.route.ReplayRouteMapper
import com.mapbox.navigation.core.replay.route.ReplayRouteOptions
import com.mapbox.navigation.core.trip.session.LocationMatcherResult
import com.mapbox.navigation.core.trip.session.LocationObserver
import com.mapbox.navigation.core.trip.session.RouteProgressObserver
import com.mapbox.navigation.tripdata.maneuver.api.MapboxManeuverApi
import com.mapbox.navigation.tripdata.progress.api.MapboxTripProgressApi
import com.mapbox.navigation.tripdata.progress.model.DistanceRemainingFormatter
import com.mapbox.navigation.tripdata.progress.model.EstimatedTimeToArrivalFormatter
import com.mapbox.navigation.tripdata.progress.model.TimeRemainingFormatter
import com.mapbox.navigation.tripdata.progress.model.TripProgressUpdateFormatter
import com.mapbox.navigation.ui.components.maneuver.view.MapboxManeuverView
import com.mapbox.navigation.ui.components.tripprogress.view.MapboxTripProgressView
import com.mapbox.navigation.ui.maps.camera.NavigationCamera
import com.mapbox.navigation.ui.maps.camera.data.FollowingFrameOptions
import com.mapbox.navigation.ui.maps.camera.data.MapboxNavigationViewportDataSource
import com.mapbox.navigation.ui.maps.location.NavigationLocationProvider
import com.mapbox.navigation.ui.maps.route.line.api.MapboxRouteLineApi
import com.mapbox.navigation.ui.maps.route.line.api.MapboxRouteLineView
import com.mapbox.navigation.ui.maps.route.line.model.MapboxRouteLineApiOptions
import com.mapbox.navigation.ui.maps.route.line.model.MapboxRouteLineViewOptions
import com.mapbox.navigation.voice.api.MapboxAudioGuidance
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.lang.ref.WeakReference

internal data class DriverGuidedNavigationRequest(
    val tripId: String,
    val stage: String,
    val originLatitude: Double,
    val originLongitude: Double,
    val destinationLatitude: Double,
    val destinationLongitude: Double,
    val accessToken: String,
)

internal object DriverGuidedNavigationSession {
    private var request: DriverGuidedNavigationRequest? = null
    private var activeView: WeakReference<DriverGuidedNavigationPlatformView>? = null
    private var attachedActivity: WeakReference<MainActivity>? = null

    fun start(activity: MainActivity, newRequest: DriverGuidedNavigationRequest): Boolean {
        if (request != null) return false

        MapboxOptions.accessToken = newRequest.accessToken
        if (!MapboxNavigationApp.isSetup()) {
            MapboxNavigationApp.setup {
                NavigationOptions.Builder(activity.applicationContext).build()
            }
        }
        MapboxAudioGuidance.getRegisteredInstance()
        if (attachedActivity?.get() !== activity) {
            attachedActivity?.get()?.let(MapboxNavigationApp::detach)
            MapboxNavigationApp.attach(activity)
            attachedActivity = WeakReference(activity)
        }

        request = newRequest
        activeView?.get()?.startNavigation(newRequest)
        return true
    }

    fun attachView(view: DriverGuidedNavigationPlatformView) {
        activeView = WeakReference(view)
        request?.let(view::startNavigation)
    }

    fun detachView(view: DriverGuidedNavigationPlatformView) {
        if (activeView?.get() !== view) return
        activeView = null
        request?.let { activeRequest ->
            view.finishNavigation("cancelled", activeRequest)
        }
    }

    @OptIn(ExperimentalPreviewMapboxNavigationAPI::class)
    fun startSimulation(speedKmh: Double): Boolean =
        activeView?.get()?.startSimulation(speedKmh) == true

    @OptIn(ExperimentalPreviewMapboxNavigationAPI::class)
    fun stopSimulation() {
        activeView?.get()?.stopSimulation()
    }

    fun finish(
        view: DriverGuidedNavigationPlatformView,
        type: String,
        activeRequest: DriverGuidedNavigationRequest,
        message: String? = null,
    ) {
        if (request != activeRequest) return
        activeView?.get()?.stopSimulation()
        request = null
        DriverGuidedNavigationEvents.emit(
            type = type,
            tripId = activeRequest.tripId,
            stage = activeRequest.stage,
            message = message,
        )
        if (activeView?.get() !== view) activeView = null
    }

    fun stop() {
        val activeRequest = request ?: return
        val view = activeView?.get()
        if (view != null) {
            view.finishNavigation("cancelled", activeRequest)
        } else {
            request = null
            DriverGuidedNavigationEvents.emit(
                type = "cancelled",
                tripId = activeRequest.tripId,
                stage = activeRequest.stage,
            )
        }
    }

    fun onLowMemory() {
        activeView?.get()?.onLowMemory()
    }

    fun detachActivity(activity: MainActivity) {
        if (attachedActivity?.get() !== activity) return
        stop()
        MapboxNavigationApp.detach(activity)
        attachedActivity = null
    }
}

internal class DriverGuidedNavigationPlatformViewFactory(
    private val activity: MainActivity,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        DriverGuidedNavigationPlatformView(activity, context)
}

internal class DriverGuidedNavigationPlatformView(
    private val activity: MainActivity,
    context: Context,
) : PlatformView, DefaultLifecycleObserver {
    private val root = LayoutInflater.from(context).inflate(
        R.layout.activity_driver_guided_navigation,
        FrameLayout(context),
        false,
    )
    private val mapView = root.findViewById<MapView>(R.id.driverNavigationMap)
    private val maneuverView =
        root.findViewById<MapboxManeuverView>(R.id.driverNavigationManeuver)
    private val tripProgressView =
        root.findViewById<MapboxTripProgressView>(R.id.driverNavigationProgress)
    private val loadingIndicator =
        root.findViewById<ProgressBar>(R.id.driverNavigationLoading)
    private lateinit var navigationLocationProvider: NavigationLocationProvider
    private lateinit var viewportDataSource: MapboxNavigationViewportDataSource
    private lateinit var navigationCamera: NavigationCamera
    private lateinit var routeLineApi: MapboxRouteLineApi
    private lateinit var routeLineView: MapboxRouteLineView
    private lateinit var maneuverApi: MapboxManeuverApi
    private lateinit var tripProgressApi: MapboxTripProgressApi
    private var mapboxNavigation: MapboxNavigation? = null
    private var activeRequest: DriverGuidedNavigationRequest? = null
    private var navigationComponentsInitialized = false
    private var navigationObserversRegistered = false
    private var mapStyleLoaded = false
    private var lifecycleStarted = false
    private var simulationActive = false
    private var disposed = false
    private var eventSent = false

    private val routesObserver = RoutesObserver { result ->
        val routes = result.navigationRoutes
        if (routes.isEmpty()) return@RoutesObserver
        routeLineApi.setNavigationRoutes(routes) { drawData ->
            mapView.mapboxMap.style?.let { style ->
                routeLineView.renderRouteDrawData(style, drawData)
            }
        }
        viewportDataSource.onRouteChanged(routes.first())
        viewportDataSource.evaluate()
        navigationCamera.requestNavigationCameraToFollowing()
        loadingIndicator.visibility = View.GONE
    }

    private val locationObserver = object : LocationObserver {
        override fun onNewRawLocation(rawLocation: Location) = Unit

        override fun onNewLocationMatcherResult(
            locationMatcherResult: LocationMatcherResult,
        ) {
            val location = locationMatcherResult.enhancedLocation
            navigationLocationProvider.changePosition(
                location = location,
                keyPoints = locationMatcherResult.keyPoints,
            )
            viewportDataSource.onLocationChanged(location)
            viewportDataSource.evaluate()
            navigationCamera.requestNavigationCameraToFollowing()
        }
    }

    private val routeProgressObserver = RouteProgressObserver { routeProgress: RouteProgress ->
        viewportDataSource.onRouteProgressChanged(routeProgress)
        viewportDataSource.evaluate()
        maneuverView.renderManeuvers(maneuverApi.getManeuvers(routeProgress))
        tripProgressView.render(tripProgressApi.getTripProgress(routeProgress))
        if (routeProgress.currentState == RouteProgressState.COMPLETE) {
            activeRequest?.let { finishNavigation("arrived", it) }
        }
    }

    init {
        root.setViewTreeLifecycleOwner(activity)
        root.findViewById<ImageButton>(R.id.driverNavigationClose).setOnClickListener {
            activeRequest?.let { finishNavigation("cancelled", it) }
        }
        root.findViewById<ImageButton>(R.id.driverNavigationRecenter).setOnClickListener {
            if (::navigationCamera.isInitialized) {
                navigationCamera.requestNavigationCameraToFollowing()
            }
        }
        activity.lifecycle.addObserver(this)
        DriverGuidedNavigationSession.attachView(this)
    }

    override fun getView(): View = root

    override fun onStart(owner: LifecycleOwner) {
        lifecycleStarted = true
        mapView.onStart()
        prepareNavigation()
    }

    override fun onStop(owner: LifecycleOwner) {
        lifecycleStarted = false
        unregisterObservers()
        mapView.onStop()
        mapboxNavigation = null
    }

    override fun onDestroy(owner: LifecycleOwner) {
        dispose()
    }

    fun startNavigation(request: DriverGuidedNavigationRequest) {
        if (disposed || activeRequest == request) return
        activeRequest = request
        eventSent = false
        loadingIndicator.visibility = View.VISIBLE
        if (lifecycleStarted) prepareNavigation()
    }

    @OptIn(ExperimentalPreviewMapboxNavigationAPI::class)
    fun startSimulation(speedKmh: Double): Boolean {
        val navigation = mapboxNavigation ?: return false
        val route = navigation.getNavigationRoutes().firstOrNull() ?: return false
        val speedMps = speedKmh / 3.6
        if (!speedMps.isFinite() || speedMps <= 0.0) return false

        val replayOptions = ReplayRouteOptions.Builder()
            .frequency(1.0)
            .maxSpeedMps(speedMps)
            .turnSpeedMps(speedMps)
            .uTurnSpeedMps(speedMps)
            .maxAcceleration(speedMps)
            .minAcceleration(-speedMps)
            .build()
        val events = ReplayRouteMapper(replayOptions)
            .mapDirectionsRouteGeometry(route.directionsRoute)
        if (events.isEmpty()) return false

        navigation.startReplayTripSession()
        navigation.mapboxReplayer.apply {
            stop()
            clearEvents()
            pushEvents(events)
            play()
        }
        simulationActive = true
        return true
    }

    @OptIn(ExperimentalPreviewMapboxNavigationAPI::class)
    fun stopSimulation() {
        if (!simulationActive) return
        simulationActive = false
        val navigation = mapboxNavigation ?: return
        navigation.mapboxReplayer.apply {
            stop()
            clearEvents()
        }
        navigation.stopTripSession()
        navigation.startTripSession()
    }

    fun finishNavigation(
        type: String,
        request: DriverGuidedNavigationRequest,
        message: String? = null,
    ) {
        if (eventSent || activeRequest != request) return
        eventSent = true
        stopSimulation()
        unregisterObservers()
        activeRequest = null
        DriverGuidedNavigationSession.finish(this, type, request, message)
    }

    fun onLowMemory() {
        mapView.onLowMemory()
    }

    override fun dispose() {
        if (disposed) return
        disposed = true
        activity.lifecycle.removeObserver(this)
        unregisterObservers()
        if (navigationComponentsInitialized) {
            routeLineApi.cancel()
            maneuverApi.cancel()
        }
        mapView.onDestroy()
        DriverGuidedNavigationSession.detachView(this)
    }

    private fun prepareNavigation() {
        if (disposed || activeRequest == null) return
        if (ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            activeRequest?.let {
                finishNavigation(
                    "error",
                    it,
                    "Permita o acesso à localização precisa para navegar.",
                )
            }
            return
        }

        val navigation = MapboxNavigationApp.current()
        if (navigation == null) {
            activeRequest?.let {
                finishNavigation(
                    "error",
                    it,
                    "Não foi possível inicializar a navegação do Mapbox.",
                )
            }
            return
        }

        val navigationChanged = mapboxNavigation !== navigation
        mapboxNavigation = navigation
        if (!navigationComponentsInitialized) {
            initializeNavigationComponents()
            navigationComponentsInitialized = true
        }
        if (!navigationObserversRegistered) {
            registerObservers()
            navigationObserversRegistered = true
        }

        if (!mapStyleLoaded) {
            mapView.mapboxMap.loadStyle(Style.MAPBOX_STREETS) {
                mapStyleLoaded = true
                requestRoute()
            }
        } else if (navigationChanged) {
            requestRoute()
        }
    }

    private fun initializeNavigationComponents() {
        navigationLocationProvider = NavigationLocationProvider()
        mapView.location.apply {
            setLocationProvider(navigationLocationProvider)
            locationPuck = createDefault2DPuck()
            enabled = true
        }

        viewportDataSource = MapboxNavigationViewportDataSource(mapView.mapboxMap)
        val density = activity.resources.displayMetrics.density
        viewportDataSource.followingPadding = EdgeInsets(
            180.0 * density,
            40.0 * density,
            170.0 * density,
            40.0 * density,
        )
        viewportDataSource.options.followingFrameOptions.apply {
            defaultPitch = 60.0
            focalPoint = FollowingFrameOptions.FocalPoint(0.5, 0.72)
            minZoom = 16.5
            maxZoom = 18.5
        }
        navigationCamera = NavigationCamera(
            mapView.mapboxMap,
            mapView.camera,
            viewportDataSource,
        )
        routeLineApi = MapboxRouteLineApi(MapboxRouteLineApiOptions.Builder().build())
        routeLineView = MapboxRouteLineView(
            MapboxRouteLineViewOptions.Builder(activity).build(),
        )

        val distanceOptions = DistanceFormatterOptions.Builder(activity).build()
        maneuverApi = MapboxManeuverApi(MapboxDistanceFormatter(distanceOptions))
        val progressFormatter = TripProgressUpdateFormatter.Builder(activity)
            .distanceRemainingFormatter(DistanceRemainingFormatter(distanceOptions))
            .timeRemainingFormatter(TimeRemainingFormatter(activity))
            .estimatedTimeToArrivalFormatter(EstimatedTimeToArrivalFormatter(activity))
            .build()
        tripProgressApi = MapboxTripProgressApi(progressFormatter)
    }

    private fun registerObservers() {
        val navigation = requireNotNull(mapboxNavigation)
        navigation.registerRoutesObserver(routesObserver)
        navigation.registerLocationObserver(locationObserver)
        navigation.registerRouteProgressObserver(routeProgressObserver)
        navigation.startTripSession()
    }

    private fun requestRoute() {
        val request = activeRequest ?: return
        val options = RouteOptions.builder()
            .applyDefaultNavigationOptions()
            .coordinatesList(
                listOf(
                    Point.fromLngLat(request.originLongitude, request.originLatitude),
                    Point.fromLngLat(
                        request.destinationLongitude,
                        request.destinationLatitude,
                    ),
                ),
            )
            .build()
        mapboxNavigation?.requestRoutes(
            options,
            object : NavigationRouterCallback {
                override fun onCanceled(routeOptions: RouteOptions, routerOrigin: String) {
                    activeRequest?.let {
                        finishNavigation("error", it, "O cálculo da rota foi cancelado.")
                    }
                }

                override fun onFailure(
                    reasons: List<RouterFailure>,
                    routeOptions: RouteOptions,
                ) {
                    activeRequest?.let {
                        finishNavigation(
                            "error",
                            it,
                            "Não foi possível calcular a rota. Verifique a conexão e tente novamente.",
                        )
                    }
                }

                override fun onRoutesReady(
                    routes: List<NavigationRoute>,
                    routerOrigin: String,
                ) {
                    mapboxNavigation?.setNavigationRoutes(routes)
                }
            },
        )
    }

    @OptIn(ExperimentalPreviewMapboxNavigationAPI::class)
    private fun unregisterObservers() {
        val navigation = mapboxNavigation ?: return
        if (!navigationObserversRegistered) return
        if (simulationActive) {
            navigation.mapboxReplayer.apply {
                stop()
                clearEvents()
            }
            simulationActive = false
        }
        navigation.unregisterRoutesObserver(routesObserver)
        navigation.unregisterLocationObserver(locationObserver)
        navigation.unregisterRouteProgressObserver(routeProgressObserver)
        navigation.stopTripSession()
        navigationObserversRegistered = false
    }
}
