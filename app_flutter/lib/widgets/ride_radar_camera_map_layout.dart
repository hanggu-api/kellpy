import 'package:flutter/material.dart';

class RideRadarCameraMapLayout extends StatelessWidget {
  const RideRadarCameraMapLayout({
    super.key,
    required this.camera,
    required this.map,
    this.cameraVisible = true,
  });

  final Widget camera;
  final Widget map;
  final bool cameraVisible;

  @override
  Widget build(BuildContext context) {
    if (!cameraVisible) {
      return SizedBox.expand(
        key: const ValueKey('ride-radar-map-pane'),
        child: map,
      );
    }

    return Column(
      children: [
        Expanded(
          flex: 4,
          child: SizedBox.expand(
            key: const ValueKey('ride-radar-camera-pane'),
            child: camera,
          ),
        ),
        Expanded(
          flex: 6,
          child: SizedBox.expand(
            key: const ValueKey('ride-radar-map-pane'),
            child: map,
          ),
        ),
      ],
    );
  }
}
