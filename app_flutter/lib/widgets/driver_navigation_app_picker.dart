import 'package:flutter/material.dart';

import '../services/navigation_service.dart';

class DriverNavigationChoice {
  const DriverNavigationChoice({
    required this.app,
    required this.saveAsDefault,
  });

  final NavigationApp? app;
  final bool saveAsDefault;
}

Future<DriverNavigationChoice?> showDriverNavigationAppPicker({
  required BuildContext context,
  required List<NavigationApp> apps,
  NavigationApp? preferredApp,
  NavigationApp? unavailableApp,
  bool showSaveAsDefault = true,
  bool allowAskEveryTime = false,
}) {
  return showModalBottomSheet<DriverNavigationChoice>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _DriverNavigationAppPicker(
      apps: apps,
      preferredApp: preferredApp,
      unavailableApp: unavailableApp,
      showSaveAsDefault: showSaveAsDefault,
      allowAskEveryTime: allowAskEveryTime,
    ),
  );
}

class _DriverNavigationAppPicker extends StatefulWidget {
  const _DriverNavigationAppPicker({
    required this.apps,
    required this.preferredApp,
    required this.unavailableApp,
    required this.showSaveAsDefault,
    required this.allowAskEveryTime,
  });

  final List<NavigationApp> apps;
  final NavigationApp? preferredApp;
  final NavigationApp? unavailableApp;
  final bool showSaveAsDefault;
  final bool allowAskEveryTime;

  @override
  State<_DriverNavigationAppPicker> createState() =>
      _DriverNavigationAppPickerState();
}

class _DriverNavigationAppPickerState
    extends State<_DriverNavigationAppPicker> {
  bool _saveAsDefault = false;

  @override
  Widget build(BuildContext context) {
    final unavailableApp = widget.unavailableApp;
    return SafeArea(
      top: false,
      left: false,
      right: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Navegar com', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              unavailableApp == null
                  ? 'Escolha o aplicativo para abrir a rota.'
                  : '${unavailableApp.label} não está disponível. Escolha outra opção.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            for (final app in widget.apps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 36, height: 36, child: _iconFor(app)),
                title: Text(app.label),
                trailing: widget.preferredApp == app
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(context).pop(
                  DriverNavigationChoice(
                    app: app,
                    saveAsDefault: !widget.showSaveAsDefault || _saveAsDefault,
                  ),
                ),
              ),
            if (widget.allowAskEveryTime)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.help_outline_rounded),
                title: const Text('Perguntar a cada navegação'),
                subtitle: const Text('Remover o aplicativo padrão salvo'),
                onTap: () => Navigator.of(context).pop(
                  const DriverNavigationChoice(app: null, saveAsDefault: true),
                ),
              ),
            if (widget.showSaveAsDefault)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Salvar como padrão neste perfil'),
                value: _saveAsDefault,
                onChanged: (value) => setState(() => _saveAsDefault = value),
              ),
          ],
        ),
      ),
    );
  }

  Widget _iconFor(NavigationApp app) => switch (app) {
    NavigationApp.inApp => Image.asset(
      'assets/icon/icone2/rota.webp',
      fit: BoxFit.contain,
    ),
    NavigationApp.googleMaps => Image.asset(
      'assets/icon/icone2/google-maps.webp',
      fit: BoxFit.contain,
    ),
    NavigationApp.waze => Image.asset(
      'assets/icon/icone2/waze.webp',
      fit: BoxFit.contain,
    ),
    NavigationApp.appleMaps => Image.asset(
      'assets/icon/icone2/maps.webp',
      fit: BoxFit.contain,
    ),
    NavigationApp.system => const Icon(Icons.public_rounded),
  };
}
