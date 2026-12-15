import CoreLocation
import Flutter
import MapboxDirections
import MapboxMaps
import MapboxNavigationCore
import MapboxNavigationUIKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var guidedNavigationBridge: DriverGuidedNavigationBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Mapa inicial via flutter_map; orientacao guiada pelo SDK nativo Mapbox.
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let bridge = DriverGuidedNavigationBridge(engine: engineBridge.engine)
    bridge.register()
    engineBridge.pluginRegistry
      .registrar(forPlugin: "DriverGuidedNavigationPlatformView")
      .register(
        DriverGuidedNavigationPlatformViewFactory(bridge: bridge),
        withId: "com.flowai.app/driver_guided_navigation"
      )
    guidedNavigationBridge = bridge
  }
}

@MainActor
private final class DriverGuidedNavigationBridge: NSObject, FlutterStreamHandler,
  NavigationViewControllerDelegate
{
  private let engine: FlutterEngine
  private var eventSink: FlutterEventSink?
  private var navigationProvider: MapboxNavigationProvider?
  private var navigationViewController: NavigationViewController?
  private weak var embeddedContainerView: UIView?
  private var currentTripId: String?
  private var currentStage: String?
  private var requestGeneration = 0
  private var requestInFlight = false
  private var terminalEventSent = false

  init(engine: FlutterEngine) {
    self.engine = engine
  }

  func register() {
    let methodChannel = FlutterMethodChannel(
      name: "com.flowai.app/guided_navigation",
      binaryMessenger: engine.binaryMessenger
    )
    let eventChannel = FlutterEventChannel(
      name: "com.flowai.app/guided_navigation/events",
      binaryMessenger: engine.binaryMessenger
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(
          code: "navigation_unavailable",
          message: "A navegação guiada não está disponível.",
          details: nil
        ))
        return
      }
      switch call.method {
      case "start":
        self.startNavigation(call.arguments, result: result)
      case "stop":
        self.stopNavigation()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    eventChannel.setStreamHandler(self)
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func startNavigation(_ rawArguments: Any?, result: @escaping FlutterResult) {
    guard let arguments = rawArguments as? [String: Any],
      let tripId = arguments["tripId"] as? String, !tripId.isEmpty,
      let stage = arguments["stage"] as? String,
      stage == "pickup" || stage == "destination",
      let accessToken = arguments["accessToken"] as? String,
      accessToken.hasPrefix("pk."),
      let originLatitude = (arguments["originLatitude"] as? NSNumber)?.doubleValue,
      let originLongitude = (arguments["originLongitude"] as? NSNumber)?.doubleValue,
      let destinationLatitude = (arguments["destinationLatitude"] as? NSNumber)?.doubleValue,
      let destinationLongitude = (arguments["destinationLongitude"] as? NSNumber)?.doubleValue,
      isValidCoordinate(latitude: originLatitude, longitude: originLongitude),
      isValidCoordinate(latitude: destinationLatitude, longitude: destinationLongitude)
    else {
      result(FlutterError(
        code: "invalid_arguments",
        message: "Os dados necessários para iniciar a navegação são inválidos.",
        details: nil
      ))
      return
    }

    guard !requestInFlight, navigationViewController == nil else {
      result(FlutterError(
        code: "navigation_busy",
        message: "Já existe uma navegação guiada aberta.",
        details: nil
      ))
      return
    }
    MapboxOptions.accessToken = accessToken
    currentTripId = tripId
    currentStage = stage
    terminalEventSent = false
    requestInFlight = true
    requestGeneration += 1
    let generation = requestGeneration

    let provider = MapboxNavigationProvider(coreConfig: .init(locationSource: .live))
    navigationProvider = provider
    let coordinates = [
      CLLocationCoordinate2D(latitude: originLatitude, longitude: originLongitude),
      CLLocationCoordinate2D(latitude: destinationLatitude, longitude: destinationLongitude),
    ]
    let request = provider.mapboxNavigation.routingProvider().calculateRoutes(
      options: NavigationRouteOptions(coordinates: coordinates)
    )
    result(true)

    Task { @MainActor [weak self] in
      switch await request.result {
      case .failure(let error):
        guard let self, self.requestGeneration == generation else { return }
        self.finishNavigation(type: "error", message: error.localizedDescription)
      case .success(let routes):
        guard let self, self.requestGeneration == generation else { return }
        self.showNavigation(
          routes: routes,
          provider: provider
        )
      }
    }
  }

  private func showNavigation(
    routes: NavigationRoutes,
    provider: MapboxNavigationProvider
  ) {
    requestInFlight = false
    let options = NavigationOptions(
      mapboxNavigation: provider.mapboxNavigation,
      voiceController: provider.routeVoiceController,
      eventsManager: provider.eventsManager()
    )
    let controller = NavigationViewController(
      navigationRoutes: routes,
      navigationOptions: options
    )
    controller.routeLineTracksTraversal = true
    controller.delegate = self
    navigationViewController = controller
    mountNavigationControllerIfPossible()
  }

  private func stopNavigation() {
    guard requestInFlight || navigationViewController != nil else { return }
    requestGeneration += 1
    reportEvent(type: "cancelled")
    clearNavigation()
  }

  func navigationViewController(
    _ navigationViewController: NavigationViewController,
    didArriveAt waypoint: Waypoint
  ) {
    reportEvent(type: "arrived")
    clearNavigation()
  }

  func navigationViewControllerDidDismiss(
    _ navigationViewController: NavigationViewController,
    byCanceling canceled: Bool
  ) {
    if !terminalEventSent {
      reportEvent(type: "cancelled")
    }
    clearNavigation()
  }

  private func finishNavigation(type: String, message: String? = nil) {
    requestInFlight = false
    reportEvent(type: type, message: message)
    clearNavigation()
  }

  private func reportEvent(type: String, message: String? = nil) {
    guard !terminalEventSent,
      let tripId = currentTripId,
      let stage = currentStage
    else { return }
    terminalEventSent = true
    var event: [String: Any] = [
      "type": type,
      "tripId": tripId,
      "stage": stage,
    ]
    if let message {
      event["message"] = message
    }
    eventSink?(event)
  }

  private func clearNavigation() {
    requestGeneration += 1
    unmountNavigationController()
    navigationViewController = nil
    navigationProvider = nil
    currentTripId = nil
    currentStage = nil
    requestInFlight = false
    terminalEventSent = false
  }

  func attachEmbeddedContainer(_ view: UIView) {
    embeddedContainerView = view
    mountNavigationControllerIfPossible()
  }

  func detachEmbeddedContainer(_ view: UIView) {
    guard embeddedContainerView === view else { return }
    embeddedContainerView = nil
    if requestInFlight || navigationViewController != nil {
      stopNavigation()
    }
  }

  private func mountNavigationControllerIfPossible() {
    guard let controller = navigationViewController,
      controller.parent == nil,
      let container = embeddedContainerView
    else { return }
    guard let parent = viewController(containing: container) else {
      finishNavigation(
        type: "error",
        message: "Não foi possível exibir a navegação no mapa."
      )
      return
    }

    parent.addChild(controller)
    controller.view.frame = container.bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    container.addSubview(controller.view)
    controller.didMove(toParent: parent)
  }

  private func unmountNavigationController() {
    guard let controller = navigationViewController,
      controller.parent != nil
    else { return }
    controller.willMove(toParent: nil)
    controller.view.removeFromSuperview()
    controller.removeFromParent()
  }

  private func viewController(containing view: UIView) -> UIViewController? {
    var responder: UIResponder? = view
    while let current = responder {
      if let viewController = current as? UIViewController {
        return viewController
      }
      responder = current.next
    }
    return nil
  }

  private func isValidCoordinate(latitude: Double, longitude: Double) -> Bool {
    latitude.isFinite && (-90...90).contains(latitude)
      && longitude.isFinite && (-180...180).contains(longitude)
  }

}

private final class DriverGuidedNavigationPlatformViewFactory: NSObject,
  FlutterPlatformViewFactory
{
  private weak var bridge: DriverGuidedNavigationBridge?

  init(bridge: DriverGuidedNavigationBridge) {
    self.bridge = bridge
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    DriverGuidedNavigationPlatformView(frame: frame, bridge: bridge)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

private final class DriverGuidedNavigationPlatformView: NSObject, FlutterPlatformView {
  private let container: UIView
  private weak var bridge: DriverGuidedNavigationBridge?

  init(frame: CGRect, bridge: DriverGuidedNavigationBridge?) {
    container = UIView(frame: frame)
    self.bridge = bridge
    super.init()
    bridge?.attachEmbeddedContainer(container)
  }

  func view() -> UIView {
    container
  }

  deinit {
    bridge?.detachEmbeddedContainer(container)
  }
}
