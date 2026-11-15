# Flutter app appearance

The shared visual source of truth for the Flutter app is
[`app_appearance.dart`](../app_flutter/lib/theme/app_appearance.dart).
Android, iOS, and Web use this same Dart configuration.

Edit that file to change:

- The shared neutral color palette, reusable spacing and typography values,
  radii, and component themes.
- Reused component colors and dimensions, including subtle card surfaces and
  borders, place-page colors, and ride-status error styling.
- The provider/driver theme and shared brand components.
- System status/navigation bar styling on native platforms.
- The Mapbox style and raster tile URL used by the map widgets on all
  platforms, plus the Carto Voyager fallback for soft, colored map details.
- Map overlay colors and dimensions, including route strokes and borders,
  destination and location markers, vehicle pins, address labels, shadows,
  and opacity.

The default Mapbox style is `mapbox://styles/mapbox/streets-v12`, giving
streets, parks, and water visible colors; a build can override it with
`--dart-define=MAPBOX_STYLE=...`. Carto Voyager is the no-Mapbox fallback.
Routes use a blue stroke with a light outline. This map-specific palette does
not change the app's neutral black-and-white theme. Offline tile caches are
separated by style so previously saved tiles do not mask a style change.

`app_theme_config.dart`, `brand_theme.dart`, and `provider_theme.dart` are
compatibility exports only. Keep new visual tokens and theme changes in
`app_appearance.dart`, rather than adding definitions to those files.

Client map layouts can provide explicit route and marker colors and widths;
those configured values override the shared defaults. To change the classic
defaults across the app, edit the map tokens in `app_appearance.dart`.

Native launcher icons and native splash-screen assets are platform resources,
not Flutter widgets, and remain in the respective Android/iOS project files.
Keep intentional page/domain accents, payment-provider colors, runtime
status/error colors, values derived from user or backend data, and map-specific
overrides distinct when they serve different meanings. Native web-form CSS and
platform splash visuals are also outside this Dart theme. Centralizing a
reusable token must preserve its existing value and must not collapse these
intentional differences into a generic brand color.
