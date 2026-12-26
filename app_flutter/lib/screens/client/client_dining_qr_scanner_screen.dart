import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/screen_layout_body.dart';

String? parseDineInQrPublicId(String? rawValue) {
  final uri = Uri.tryParse(rawValue?.trim() ?? '');
  if (uri == null ||
      uri.scheme != 'flowai' ||
      uri.host != 'dine-in' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 1) {
    return null;
  }

  final publicId = uri.pathSegments.single;
  final isUuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  ).hasMatch(publicId);
  return isUuid ? publicId : null;
}

class ClientDiningQrScannerScreen extends StatefulWidget {
  const ClientDiningQrScannerScreen({super.key, this.service});

  final StoreService? service;

  @override
  State<ClientDiningQrScannerScreen> createState() =>
      _ClientDiningQrScannerScreenState();
}

class _ClientDiningQrScannerScreenState
    extends State<ClientDiningQrScannerScreen> {
  late final MobileScannerController _scanner;
  late final StoreService _service;
  late final bool _ownsService;
  bool _resolving = false;
  String? _lastInvalidCode;

  @override
  void initState() {
    super.initState();
    _scanner = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
    );
    _ownsService = widget.service == null;
    _service =
        widget.service ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
  }

  @override
  void dispose() {
    _scanner.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_resolving) return;
    for (final barcode in capture.barcodes) {
      final publicId = parseDineInQrPublicId(barcode.rawValue);
      if (publicId != null) {
        unawaited(_resolveTable(publicId));
        return;
      }
      final invalidCode = barcode.rawValue?.trim();
      if (invalidCode != null &&
          invalidCode.isNotEmpty &&
          invalidCode != _lastInvalidCode) {
        _lastInvalidCode = invalidCode;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Este QR não é válido para mesas do Fluox.'),
          ),
        );
      }
    }
  }

  Future<void> _resolveTable(String publicId) async {
    if (_resolving) return;
    setState(() => _resolving = true);
    var navigated = false;
    try {
      await _scanner.stop();
      if (!mounted) return;
      final table = await _service.resolveDiningTable(publicId);
      if (!mounted) return;
      final cart = context.read<StoreCart?>();
      if (cart == null) {
        throw StateError('A sacola não está disponível. Tente novamente.');
      }
      final attached = cart.attachDiningTable(
        storeKey: table.storeId,
        storeSlug: table.storeSlug,
        storeName: table.storeName,
        tablePublicId: table.publicId,
        tableLabel: table.label,
        orderChannel: 'QR',
      );
      if (!attached) {
        throw StateError(
          'Finalize ou esvazie a sacola atual antes de iniciar um pedido em outra mesa.',
        );
      }
      if (!mounted) return;
      context.go(Uri(path: '/${table.storeSlug}').toString());
      navigated = true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_errorMessage(error))));
      }
    } finally {
      if (mounted) {
        setState(() => _resolving = false);
        if (!navigated) await _restartScanner();
      }
    }
  }

  Future<void> _restartScanner() async {
    try {
      await _scanner.start();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível reabrir a câmera: $error')),
      );
    }
  }

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  Widget _buildScanner() => Stack(
    fit: StackFit.expand,
    children: [
      MobileScanner(
        controller: _scanner,
        onDetect: _onDetect,
        onDetectError: (error, _) {
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Falha ao ler o QR: $error')));
        },
        errorBuilder: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.no_photography_outlined,
                  color: Colors.white,
                  size: 48,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Não foi possível acessar a câmera. Verifique a permissão '
                  'e tente novamente.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _restartScanner,
                  child: const Text('Tentar novamente'),
                ),
              ],
            ),
          ),
        ),
      ),
      Positioned(
        top: 20,
        left: 24,
        right: 24,
        child: Text(
          'Aponte para o QR da mesa enquanto a sessão estiver aberta.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: Colors.white,
            shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
          ),
        ),
      ),
      Center(
        child: IgnorePointer(
          child: Container(
            width: 252,
            height: 252,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 3),
              borderRadius: BorderRadius.circular(24),
            ),
          ),
        ),
      ),
      if (_resolving)
        ColoredBox(
          color: Colors.black54,
          child: Center(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 18,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 14),
                    Text(
                      'Abrindo o cardápio…',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      Positioned(
        left: 24,
        right: 24,
        bottom: 24,
        child: SafeArea(
          top: false,
          child: Text(
            'A câmera lê somente o identificador público da mesa.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.white,
              shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.ink,
    appBar: AppBar(
      title: const Text('Escanear mesa'),
      foregroundColor: Colors.white,
      backgroundColor: AppAppearance.ink,
    ),
    body: ScreenLayoutBody(
      screenKey: 'client_dining_scan',
      tokenProvider: () => context.read<AuthProvider>().token,
      requireDatabaseLayout: false,
      useChildWhenUnconfigured: true,
      renderScreenTitle: false,
      applyPageGutter: false,
      loadingWidget: const Center(child: CircularProgressIndicator()),
      child: _buildScanner(),
    ),
  );
}
