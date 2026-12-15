import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../theme/app_appearance.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../theme/provider_theme.dart';
import '../../models/home_layout.dart';
import '../../modules/media/media_selection_service.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/vehicle_form_fields.dart';
import '../../widgets/driver_profile_header.dart';
import '../../data/vehicle_catalog.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/remote_asset_image.dart';
import 'provider_home_bottom_nav.dart';

class ProviderProfileScreen extends StatefulWidget {
  final ProviderApi? api;
  final http.Client? layoutClient;
  final bool pointOnly;
  const ProviderProfileScreen({
    super.key,
    this.api,
    this.layoutClient,
    this.pointOnly = false,
  });
  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _bio = TextEditingController();
  final _plate = TextEditingController();
  final _vehicleForm = VehicleFormValues();
  late final ProviderApi _api;
  String? _error;
  String _serverTitle = 'Perfil e veículo';
  bool _loading = true, _saving = false;
  bool _uploadingAvatar = false;
  final _avatarPicker = MediaSelectionService();
  bool _editingVehicle = true;
  double _ratingAvg = 0;
  int _ratingCount = 0;
  int _completedTrips = 0;
  bool _pointLoading = false;
  bool _pointConfigured = false;
  bool _pointConnected = false;
  bool _pointReady = false;
  bool _pointDisconnecting = false;
  bool _pointDeviceUpdating = false;
  String? _pointSelectedDeviceId;
  String? _pointError;
  List<Map<String, dynamic>> _pointDevices = [];
  bool _readinessLoading = false;
  bool _readinessReady = false;
  String? _readinessError;
  List<Map<String, dynamic>> _readinessChecks = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    if (widget.pointOnly) {
      _loading = false;
    } else {
      _load();
    }
    unawaited(_loadPointSetup());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadPointSetup());
    }
  }

  Future<void> _loadPointSetup() async {
    if (_pointLoading) return;
    setState(() {
      _pointLoading = true;
      _pointError = null;
    });
    var statusLoaded = false;
    try {
      final status =
          await _api.request(
                'GET',
                '/payments/mercadopago-point/provider/status',
              )
              as Map;
      statusLoaded = true;
      final accountConnected = status['connected'] == true;
      if (!mounted) return;
      setState(() {
        _pointConfigured = status['configured'] == true;
        _pointConnected = accountConnected;
        _pointReady = false;
        _pointSelectedDeviceId = status['pointDeviceId'] is String
            ? status['pointDeviceId'] as String
            : null;
        _pointDevices = [];
      });
      final devicesResponse = accountConnected
          ? await _api.request(
              'GET',
              '/payment-accounts/me/terminals?context=driver',
            )
          : null;
      if (!mounted) return;
      if (status['connected'] == true &&
          (devicesResponse is! Map || devicesResponse['devices'] is! List)) {
        throw StateError('Não foi possível validar a conexão Mercado Pago.');
      }
      final devices =
          devicesResponse is Map && devicesResponse['devices'] is List
          ? (devicesResponse['devices'] as List)
                .whereType<Map>()
                .map((device) => Map<String, dynamic>.from(device))
                .toList()
          : <Map<String, dynamic>>[];
      var selectedDeviceId =
          devicesResponse is Map &&
              devicesResponse['selectedDeviceId'] is String
          ? devicesResponse['selectedDeviceId'] as String
          : null;
      if (selectedDeviceId == null && devices.length == 1) {
        final onlyDeviceId = devices.single['id'];
        if (onlyDeviceId is String && onlyDeviceId.isNotEmpty) {
          await _api.request(
            'POST',
            '/payment-accounts/me/terminals/select?context=driver',
            {'deviceId': onlyDeviceId},
          );
          if (!mounted) return;
          selectedDeviceId = onlyDeviceId;
        }
      }
      final selectedDevice = devices
          .where((device) => device['id'] == selectedDeviceId)
          .firstOrNull;
      final connectionVerified = accountConnected;
      setState(() {
        _pointConnected = connectionVerified;
        _pointReady =
            connectionVerified &&
            status['pointReady'] == true &&
            selectedDevice != null &&
            selectedDevice['operatingMode'] == 'PDV';
        _pointSelectedDeviceId = selectedDeviceId;
        _pointDevices = devices;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _pointReady = false;
          _pointDevices = [];
          if (!statusLoaded) {
            _pointConfigured = false;
            _pointConnected = false;
            _pointSelectedDeviceId = null;
          }
          _pointError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _pointLoading = false);
        unawaited(_loadReadiness());
      }
    }
  }

  Future<void> _loadReadiness() async {
    if (_readinessLoading) return;
    setState(() {
      _readinessLoading = true;
      _readinessError = null;
    });
    try {
      final response = await _api.request('GET', '/providers/readiness');
      if (response is! Map ||
          response['ready'] is! bool ||
          response['checks'] is! List) {
        throw StateError('Resposta inválida ao carregar o checklist.');
      }
      final rawChecks = response['checks'] as List;
      final checks = rawChecks
          .whereType<Map>()
          .map((check) => Map<String, dynamic>.from(check))
          .toList();
      if (checks.length != rawChecks.length ||
          checks.any(
            (check) =>
                check['key'] is! String ||
                check['label'] is! String ||
                check['ready'] is! bool ||
                check['required'] is! bool ||
                check['message'] is! String,
          )) {
        throw StateError('Resposta inválida ao carregar o checklist.');
      }
      if (!mounted) return;
      setState(() {
        _readinessReady = response['ready'] as bool;
        _readinessChecks = checks;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _readinessReady = false;
          _readinessChecks = [];
          _readinessError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _readinessLoading = false);
    }
  }

  Future<void> _showReadinessChecklist() async {
    await _loadReadiness();
    if (!mounted) return;
    await showAppFullScreenBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> refresh() async {
              final request = _loadReadiness();
              setSheetState(() {});
              await request;
              setSheetState(() {});
            }

            return SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
              ),
              child: _readinessCard(
                onBack: () => Navigator.of(sheetContext).pop(),
                onRefresh: () => unawaited(refresh()),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _connectPoint() async {
    try {
      final response = await _api.request(
        'POST',
        '/payment-accounts/me/connect?context=driver',
      );
      final url = response is Map ? response['authorizationUrl'] : null;
      final uri = url is String ? Uri.tryParse(url) : null;
      if (uri == null ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception(
          'Não foi possível abrir a autorização do Mercado Pago.',
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    }
  }

  Future<void> _disconnectPoint({bool reconnect = false}) async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          reconnect
              ? 'Trocar conta Mercado Pago?'
              : 'Desconectar conta Mercado Pago?',
        ),
        content: const Text(
          'O Killpy removerá o vínculo desta conta e da maquininha. '
          'A autorização e o histórico continuam na sua conta Mercado Pago. '
          'Você poderá conectar outra conta depois.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              reconnect ? 'Continuar para trocar' : 'Desconectar do Killpy',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _pointDisconnecting = true);
    try {
      await _api.request(
        'POST',
        '/payment-accounts/me/disconnect?context=driver',
      );
      if (!mounted) return;
      await _loadPointSetup();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              reconnect
                  ? 'Conta desvinculada. Conecte a nova conta Mercado Pago.'
                  : 'Conta Mercado Pago desconectada do Killpy.',
            ),
          ),
        );
      }
      if (reconnect && mounted) await _connectPoint();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pointDisconnecting = false);
    }
  }

  Future<void> _selectPointDevice(String deviceId) async {
    if (_pointDeviceUpdating) return;
    setState(() => _pointDeviceUpdating = true);
    try {
      await _api.request(
        'POST',
        '/payment-accounts/me/terminals/select?context=driver',
        {'deviceId': deviceId},
      );
      await _loadPointSetup();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pointDeviceUpdating = false);
    }
  }

  Future<void> _showPointDeviceRestartNotice({required bool activating}) async {
    if (!mounted) return;
    await showAppFullscreenModal<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reinicie a maquininha'),
        content: Text(
          activating
              ? 'O Mercado Pago aceitou o modo PDV. Para aplicar a mudança no '
                    'terminal, reinicie a maquininha (desligue e ligue novamente). '
                    'Só receba pagamentos Point após reiniciá-la.'
              : 'O Mercado Pago aceitou o modo STANDALONE. Para aplicar a '
                    'mudança no terminal, reinicie a maquininha (desligue e '
                    'ligue novamente). Até reiniciar, ela pode continuar '
                    'exibindo a tela do PDV.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  Future<void> _activatePointDevice(String deviceId) async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ativar maquininha Point'),
        content: const Text(
          'O terminal selecionado será configurado no modo PDV para receber cobranças iniciadas pelo Killpy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ativar terminal'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _pointDeviceUpdating = true);
    try {
      await _api.request(
        'POST',
        '/payment-accounts/me/terminals/activate?context=driver',
        {'deviceId': deviceId, 'consent': true},
      );
      await _loadPointSetup();
      await _showPointDeviceRestartNotice(activating: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pointDeviceUpdating = false);
    }
  }

  Future<void> _deactivatePointDevice() async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desativar modo PDV?'),
        content: const Text(
          'Você ficará offline para novas chamadas. A maquininha será alterada '
          'para o modo independente (STANDALONE) e não receberá cobranças '
          'Point pelo Killpy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ficar offline e desativar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _pointDeviceUpdating = true);
    try {
      await _api.request(
        'POST',
        '/payment-accounts/me/terminals/deactivate?context=driver',
      );
      await _loadPointSetup();
      await _showPointDeviceRestartNotice(activating: false);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pointDeviceUpdating = false);
    }
  }

  Widget _pointStepCard({
    required int step,
    required String title,
    required bool enabled,
    required bool complete,
    required Widget content,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: SizedBox(
        width: double.infinity,
        child: Card(
          margin: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing4,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing8,
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      complete ? Icons.check_circle : Icons.circle_outlined,
                      color: complete
                          ? AppAppearance.paletteGreen
                          : enabled
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppAppearance.layoutSize10),
                    Expanded(
                      child: Text(
                        '$step. $title',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                content,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mercadoPagoPointCard() {
    final selectedDevice = _pointDevices
        .where((device) => device['id'] == _pointSelectedDeviceId)
        .firstOrNull;
    final selectedDeviceId = _pointSelectedDeviceId;
    final deviceSelectionEnabled = _pointConnected && !_pointLoading;
    final pdvEnabled =
        _pointConnected && selectedDeviceId != null && !_pointLoading;
    final hasSingleDevice = _pointDevices.length == 1;
    final deviceActionBusy = _pointLoading || _pointDeviceUpdating;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _pointStepCard(
          step: 1,
          title: 'Integrar conta',
          enabled: true,
          complete: _pointConnected,
          content: !_pointConfigured
              ? const Text(
                  'A integração Mercado Pago ainda não foi configurada pelo suporte.',
                  style: TextStyle(color: AppAppearance.paletteDeepOrange),
                )
              : _pointConnected
              ? OutlinedButton.icon(
                  onPressed: _pointDisconnecting || _pointDeviceUpdating
                      ? null
                      : () => _disconnectPoint(reconnect: true),
                  icon: _pointDisconnecting
                      ? const SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: const Text('Trocar conta'),
                )
              : FilledButton.icon(
                  onPressed: _pointLoading ? null : _connectPoint,
                  icon: const Icon(Icons.link_rounded),
                  label: const Text('Integrar conta Mercado Pago'),
                ),
        ),
        _pointStepCard(
          step: 2,
          title: 'Selecionar maquininha',
          enabled: deviceSelectionEnabled,
          complete: selectedDevice != null,
          content: !_pointConnected
              ? const Text('Integre sua conta para listar as maquininhas.')
              : _pointLoading && _pointDevices.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _pointDevices.isEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _pointError == null
                          ? 'Nenhuma maquininha Point encontrada nesta conta.'
                          : _pointError!,
                      style: TextStyle(
                        color: _pointError == null
                            ? null
                            : AppAppearance.paletteRed,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    OutlinedButton.icon(
                      onPressed: deviceActionBusy ? null : _loadPointSetup,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Atualizar lista'),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasSingleDevice)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const PaymentMachineIcon(
                          color: DriverColors.ink,
                        ),
                        title: Text(
                          'Maquininha ${_pointDevices.single['id']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          selectedDevice == null
                              ? 'Selecionando automaticamente...'
                              : 'Selecionada automaticamente',
                        ),
                        trailing: selectedDevice == null
                            ? const SizedBox(
                                width: AppAppearance.layoutSize20,
                                height: AppAppearance.layoutSize20,
                                child: CircularProgressIndicator(
                                  strokeWidth: AppAppearance.layoutSize2,
                                ),
                              )
                            : const Icon(
                                Icons.check_circle,
                                color: AppAppearance.paletteGreen,
                              ),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue:
                            _pointDevices.any(
                              (device) => device['id'] == selectedDeviceId,
                            )
                            ? selectedDeviceId
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Maquininha Point',
                          border: OutlineInputBorder(),
                        ),
                        hint: const Text('Escolha sua maquininha'),
                        items: [
                          for (final device in _pointDevices)
                            DropdownMenuItem<String>(
                              value: device['id'] as String,
                              child: Text(
                                '${device['id']}'
                                '${device['operatingMode'] == null ? '' : ' · ${device['operatingMode']}'}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: !deviceSelectionEnabled || deviceActionBusy
                            ? null
                            : (value) {
                                if (value != null &&
                                    value != selectedDeviceId) {
                                  unawaited(_selectPointDevice(value));
                                }
                              },
                      ),
                    OutlinedButton.icon(
                      onPressed: deviceActionBusy ? null : _loadPointSetup,
                      icon: deviceActionBusy
                          ? const SizedBox(
                              width: AppAppearance.layoutSize18,
                              height: AppAppearance.layoutSize18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded),
                      label: const Text('Atualizar lista'),
                    ),
                  ],
                ),
        ),
        _pointStepCard(
          step: 3,
          title: 'Habilitar modo PDV',
          enabled: pdvEnabled,
          complete: _pointReady,
          content: selectedDeviceId == null
              ? const Text('Selecione uma maquininha para continuar.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _pointReady
                          ? 'PDV ativo. Você pode receber cobranças Point.'
                          : 'PDV desativado. Ative para receber chamadas Point.',
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    _pointReady
                        ? OutlinedButton.icon(
                            onPressed: deviceActionBusy
                                ? null
                                : _deactivatePointDevice,
                            icon: deviceActionBusy
                                ? const SizedBox(
                                    width: AppAppearance.layoutSize18,
                                    height: AppAppearance.layoutSize18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  )
                                : const Icon(Icons.power_settings_new_rounded),
                            label: const Text('Desativar PDV'),
                          )
                        : FilledButton.icon(
                            onPressed: deviceActionBusy
                                ? null
                                : () => _activatePointDevice(selectedDeviceId),
                            icon: deviceActionBusy
                                ? const SizedBox(
                                    width: AppAppearance.layoutSize18,
                                    height: AppAppearance.layoutSize18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  )
                                : PaymentMachineIcon(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                            label: const Text('Habilitar PDV'),
                          ),
                  ],
                ),
        ),
        Card(
          margin: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing0,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing10,
          ),
          child: OutlinedButton.icon(
            onPressed: _readinessLoading ? null : _showReadinessChecklist,
            icon: _readinessLoading
                ? const SizedBox(
                    width: AppAppearance.layoutSize18,
                    height: AppAppearance.layoutSize18,
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2,
                    ),
                  )
                : const Icon(Icons.checklist_rounded),
            label: const Text('Ver checklist para receber chamadas'),
          ),
        ),
      ],
    );
  }

  Widget _readinessCard({
    required VoidCallback onBack,
    VoidCallback? onRefresh,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: AppAppearance.spacing8),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('provider-readiness-back'),
                  tooltip: 'Voltar',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: AppAppearance.layoutSize4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Checklist para receber chamadas',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Text(
                        _readinessReady
                            ? 'Pronto para receber chamadas.'
                            : 'Conclua os itens obrigatórios para ficar disponível.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Atualizar checklist',
                  onPressed: _readinessLoading
                      ? null
                      : onRefresh ?? () => unawaited(_loadReadiness()),
                  icon: _readinessLoading
                      ? const SizedBox(
                          width: AppAppearance.layoutSize20,
                          height: AppAppearance.layoutSize20,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            if (_readinessError != null) ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              Text(
                'Não foi possível carregar o checklist: $_readinessError',
                style: TextStyle(color: colors.error),
              ),
              TextButton(
                onPressed: _readinessLoading
                    ? null
                    : onRefresh ?? () => unawaited(_loadReadiness()),
                child: const Text('Tentar novamente'),
              ),
            ] else if (_readinessChecks.isEmpty && _readinessLoading) ...[
              const Padding(
                padding: EdgeInsets.symmetric(
                  vertical: AppAppearance.spacing16,
                ),
                child: Center(child: CircularProgressIndicator()),
              ),
            ] else ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              for (final check in _readinessChecks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    check['ready'] == true
                        ? Icons.check_circle_rounded
                        : check['required'] == true
                        ? Icons.radio_button_unchecked_rounded
                        : Icons.remove_circle_outline_rounded,
                    color: check['ready'] == true
                        ? colors.primary
                        : check['required'] == true
                        ? colors.error
                        : colors.onSurfaceVariant,
                  ),
                  title: Text(check['label'] as String),
                  subtitle: Text(
                    check['ready'] == true
                        ? 'Concluído'
                        : check['required'] == true
                        ? check['message'] as String
                        : 'Não obrigatório para receber chamadas.',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Montadores dos blocos genéricos. Os valores (controladores, validação) são
  /// do app; o que o servidor manda é a apresentação.
  /// Quando o veículo já está salvo, os blocos do veículo viram o card Uber.
  static const _vehicleBlockNames = {
    'vehicle',
    'vehicleBrand',
    'vehicleModel',
    'vehicleColor',
    'vehicleYear',
    'vehiclePlate',
  };

  Map<String, BlockBuilder> get _builders {
    final builders = <String, BlockBuilder>{
      'banner': (context, block) => LayoutBlocks.banner(context, block),
      'list_row': (context, block) => LayoutBlocks.listRow(context, block),
      'text_block': (context, block) => LayoutBlocks.text(context, block),
      'spacer': (context, block) => LayoutBlocks.spacer(block),
      'divider': (context, block) => LayoutBlocks.divider(context, block),
      'screen_title': (context, block) => const SizedBox.shrink(),
      'field': (context, block) {
        final name = block.props['name'] as String?;
        if (name != null && _vehicleBlockNames.contains(name)) {
          return _vehicleServerBlock(context, block);
        }
        return _field(block);
      },
      'select': (context, block) {
        if ((block.props['name'] as String?) == 'vehicle') {
          return _vehicleServerBlock(context, block);
        }
        return _select(block);
      },
    };
    if (_showVehicleCard) {
      // Card já salvo: troca o salvar pelo botão de editar o veículo.
      builders['action_button'] = (context, block) {
        final action = block.props['action'] ?? block.props['actionId'];
        if (action != 'save_profile' && action != 'provider.profile.save') {
          return const SizedBox.shrink();
        }
        return Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _saving
                ? null
                : () => setState(() => _editingVehicle = true),
            icon: const Icon(
              Icons.edit_rounded,
              size: AppAppearance.layoutSize18,
            ),
            label: const Text('Editar veículo'),
          ),
        );
      };
    }
    return builders;
  }

  /// Bloco do veículo no layout server-driven: card Uber quando salvo,
  /// formulário nativo completo quando estiver editando. Os blocos de
  /// modelo/cor/ano são escondidos (cobertos pelo formulário); a placa
  /// continua como campo separado para não duplicar.
  Widget _vehicleServerBlock(BuildContext context, LayoutBlock block) {
    final name = block.props['name'] as String?;
    if (_showVehicleCard) {
      final isAnchor = name == 'vehicle' || name == 'vehicleModel';
      if (!isAnchor) return const SizedBox.shrink();
      final auth = context.read<AuthProvider>();
      return _vehicleCard(auth);
    }
    if (name == 'vehicle') {
      // Edição: um único formulário nativo (tipo→marca→modelo, cor, ano).
      return VehicleFormFields(
        values: _vehicleForm,
        enabled: !_saving,
        showPlate: false,
        onChanged: (_) => setState(() {
          _plate.text = _vehicleForm.plate ?? _plate.text;
        }),
      );
    }
    if (name == 'vehiclePlate') return _field(block);
    return const SizedBox.shrink();
  }

  Widget _field(LayoutBlock block) {
    final name = block.props['name'] as String?;
    if (name == null) return const SizedBox.shrink();
    final controller = _controllerFor(name);
    if (controller == null) return const SizedBox.shrink();
    return TextFormField(
      controller: controller,
      maxLength: _intProp(block, 'maxLength', 120),
      maxLines: _intProp(block, 'maxLines', 1),
      keyboardType: LayoutBlocks.keyboardOf(block),
      textCapitalization: LayoutBlocks.capitalizationOf(block),
      decoration: InputDecoration(
        labelText: block.textOr('', 'label'),
        helperText: block.props['helper'] as String?,
      ),
      validator: _validatorFor(name),
    );
  }

  Widget _select(LayoutBlock block) {
    final name = block.props['name'] as String?;
    final options = RideOption.listFrom(block.props, 'options');
    if (name == null || name != 'vehicle' || options.isEmpty) {
      return const SizedBox.shrink();
    }
    return DropdownButtonFormField<String>(
      initialValue: _vehicleForm.type,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: _saving
          ? null
          : (value) => setState(() {
              _vehicleForm.type = value;
              _vehicleForm.brand = null;
              _vehicleForm.model = null;
            }),
      validator: (v) =>
          v == null ? block.textOr('Selecione uma opção', 'error') : null,
    );
  }

  int _intProp(LayoutBlock block, String key, int fallback) {
    final value = block.props[key];
    return value is num ? value.toInt().clamp(1, 500) : fallback;
  }

  TextEditingController? _controllerFor(String name) {
    switch (name) {
      case 'bio':
        return _bio;
      case 'vehiclePlate':
        return _plate;
      default:
        return null;
    }
  }

  /// Validações ficam no código: são regra de negócio, não apresentação.
  /// O painel controla o rótulo e a dica (`helper`).
  String? Function(String?) _validatorFor(String name) => (value) {
    final text = value?.trim() ?? '';
    switch (name) {
      case 'vehicleModel':
      case 'vehicleColor':
        return text.length < 2 ? 'Campo obrigatório' : null;
      case 'vehiclePlate':
        return RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(text)
            ? null
            : 'Placa inválida';
      default:
        return null;
    }
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _api.request('GET', '/providers/me') as Map;
      if (!mounted) return;
      _bio.text = profile['bio'] as String? ?? '';
      String? asString(Object? v) => v is String && v.isNotEmpty ? v : null;
      final type = asString(profile['vehicleType']);
      _vehicleForm
        ..type = ['carro', 'moto'].contains(type) ? type : null
        ..brand = asString(profile['vehicleBrand'])
        ..model = asString(profile['vehicleModel'])
        ..color = asString(profile['vehicleColor'])
        ..year = asString(profile['vehicleYear'])
        ..plate = asString(profile['vehiclePlate']);
      _plate.text = _vehicleForm.plate ?? '';
      _ratingAvg = _asDouble(profile['ratingAvg']);
      _ratingCount = _asInt(profile['ratingCount']);
      _completedTrips = _asInt(profile['completedTrips']);
      // Se já existe veículo salvo, mostra o card estilo Uber em vez do form.
      _editingVehicle = !_hasSavedVehicle;
      unawaited(_loadEarnings());
    } catch (e) {
      if (mounted) _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  int _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  bool get _hasSavedVehicle =>
      (_vehicleForm.model?.trim().isNotEmpty == true) &&
      (_vehicleForm.plate?.trim().isNotEmpty == true ||
          _plate.text.trim().isNotEmpty);

  bool get _showVehicleCard => _hasSavedVehicle && !_editingVehicle;

  Color get _vehicleColor =>
      VehicleCatalog.colorOf(_vehicleForm.color)?.sample ??
      AppAppearance.colorFF9AA3B2;

  Future<void> _loadEarnings() async {
    try {
      final earnings = await _api.request('GET', '/providers/earnings');
      if (!mounted || earnings is! Map) return;
      final trips = _asInt(earnings['completedTrips']);
      if (trips > 0 && trips != _completedTrips) {
        setState(() => _completedTrips = trips);
      }
    } catch (_) {
      // Earnings é só complemento do card (nº de viagens); ignora falha.
    }
  }

  /// Abre o seletor da foto do motorista (câmera/galeria) e envia para
  /// `PUT /providers/me/avatar`. A foto aparece no cabeçalho e no card do
  /// veículo (também é exibida ao cliente durante a viagem).
  Future<void> _changeAvatar() async {
    final auth = context.read<AuthProvider>();
    final hasPhoto = avatarImageProvider(auth.user?.avatarUrl) != null;
    final action = await showAppFullScreenBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar foto'),
              onTap: () => Navigator.of(sheetContext).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher da galeria'),
              onTap: () => Navigator.of(sheetContext).pop('gallery'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remover foto'),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'remove') {
      await _saveAvatar('');
      return;
    }
    final file = await _avatarPicker.pickImage(
      source: action == 'camera' ? MediaSource.camera : MediaSource.gallery,
      imageQuality: 60,
      maxWidth: 512,
      maxHeight: 512,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return;
    final mime = file.mimeType?.isNotEmpty == true
        ? file.mimeType!
        : 'image/jpeg';
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    await _saveAvatar(dataUrl);
  }

  Future<void> _saveAvatar(String dataUrl) async {
    setState(() => _uploadingAvatar = true);
    try {
      final response = await _api.request('PUT', '/providers/me/avatar', {
        'avatarUrl': dataUrl,
      });
      if (!mounted) return;
      final saved = response is Map ? response['avatarUrl'] as String? : null;
      context.read<AuthProvider>().updateUserAvatar(saved);
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _save({
    bool validate = true,
    Map<String, dynamic>? values,
  }) async {
    if (_saving || (validate && !_form.currentState!.validate())) return;
    setState(() => _saving = true);
    try {
      // Layout server-driven manda `vehicle`; o nativo usa controllers.
      final vehicleType =
          (values?['vehicle'] ?? values?['vehicleType']) as String?;
      if (vehicleType == 'carro' || vehicleType == 'moto') {
        _vehicleForm.type = vehicleType;
      }
      final bioText = (values?['bio'])?.toString() ?? _bio.text.trim();
      final plateText = (values?['vehiclePlate'])?.toString() ?? _plate.text;
      _vehicleForm
        ..brand = (values?['vehicleBrand'])?.toString() ?? _vehicleForm.brand
        ..model = (values?['vehicleModel'])?.toString() ?? _vehicleForm.model
        ..color = (values?['vehicleColor'])?.toString() ?? _vehicleForm.color
        ..year = (values?['vehicleYear'])?.toString() ?? _vehicleForm.year
        ..plate = plateText.trim().isEmpty
            ? null
            : plateText.trim().toUpperCase();
      await _api.request('PUT', '/providers/me', {
        'bio': bioText,
        'vehicleType': _vehicleForm.type,
        'vehicleBrand': _vehicleForm.brand,
        'vehicleModel': _vehicleForm.model,
        'vehicleColor': _vehicleForm.color,
        'vehicleYear': _vehicleForm.year,
        'vehiclePlate': _vehicleForm.plate,
      });
      unawaited(_loadReadiness());
      _plate.text = _vehicleForm.plate ?? '';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perfil e veículo salvos.')),
        );
        // Após salvar, esconde o formulário e mostra o card estilo Uber.
        setState(() => _editingVehicle = false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final controller in [_bio, _plate]) {
      controller.dispose();
    }
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final fallbackWidgets = _fixedBody(auth)..removeLast();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.pointOnly ? 'Maquininha Point' : _serverTitle),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.pointOnly
                    ? [
                        ScreenLayoutBody(
                          screenKey: 'provider_point',
                          tokenProvider: () =>
                              context.read<AuthProvider>().token,
                          client: widget.layoutClient,
                          useChildWhenUnconfigured: true,
                          useChildForConfiguredLayout: true,
                          expandNativeContent: false,
                          renderScreenTitle: false,
                          loadingWidget: _mercadoPagoPointCard(),
                          child: _mercadoPagoPointCard(),
                        ),
                      ]
                    : [
                        ScreenLayoutBody(
                          screenKey: 'provider_profile',
                          tokenProvider: () =>
                              context.read<AuthProvider>().token,
                          client: widget.layoutClient,
                          useChildWhenUnconfigured: true,
                          expandNativeContent: false,
                          onLayoutLoaded: (layout) {
                            final title = LayoutBlocks.appBarTitle(layout);
                            if (mounted &&
                                title != null &&
                                title != _serverTitle) {
                              setState(() => _serverTitle = title);
                            }
                          },
                          builders: _builders,
                          actions: {
                            'provider.profile.save': (values) =>
                                _save(validate: false, values: values),
                            'save_profile': (values) =>
                                _save(validate: false, values: values),
                          },
                          child: Form(
                            key: _form,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                AppAppearance.pageGutter(context),
                                AppAppearance.spacing20,
                                AppAppearance.pageGutter(context),
                                AppAppearance.spacing20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: fallbackWidgets,
                              ),
                            ),
                          ),
                        ),
                        _mercadoPagoPointCard(),
                        const AccountDeletionButton(),
                      ],
              ),
            ),
      bottomNavigationBar: ProviderHomeBottomNav(
        selectedTab: 3,
        pointReady: _pointReady,
        onHomeTap: () => context.go('/provider/home'),
        onSocialTap: () => context.go('/provider/social'),
        onChargeTap: () => context.push('/provider/point-charge'),
        onProfileTap: () => context.go('/provider/settings'),
      ),
    );
  }

  Widget _vehicleCard(AuthProvider auth) {
    final user = auth.user;
    final name = auth.user?.name.trim();
    final firstName = (name == null || name.isEmpty)
        ? 'Motorista'
        : name.split(RegExp(r'\s+')).first;
    final isMoto = _vehicleForm.type == 'moto';
    final model = (_vehicleForm.model?.trim().isNotEmpty == true)
        ? _vehicleForm.model!.trim()
        : (isMoto ? 'Moto' : 'Carro');
    final colorName = (_vehicleForm.color?.trim().isNotEmpty == true)
        ? _vehicleForm.color!.trim()
        : null;
    final vehicleLabel = colorName == null ? model : '$model - $colorName';
    final plate =
        (_vehicleForm.plate?.trim().isNotEmpty == true
                ? _vehicleForm.plate!.trim()
                : _plate.text.trim())
            .toUpperCase();
    final ratingLabel = _ratingCount > 0
        ? _ratingAvg.toStringAsFixed(1)
        : 'Novo';
    // Ícones claros (branco/prata/bege) ganham fundo escuro para contraste.
    final vehicleColor = _vehicleColor;
    final luminance = vehicleColor.computeLuminance();
    final onVehicle = luminance > 0.6
        ? DriverColors.ink
        : AppAppearance.paletteWhite;
    final avatar = avatarImageProvider(user?.avatarUrl);
    final showAvatar = avatar != null;
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: DriverColors.surfaceLow,
        borderRadius: BorderRadius.circular(DriverColors.radiusCard),
        border: Border.all(color: DriverColors.inputBorder),
        boxShadow: const [AppAppearance.componentShadow13],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showAvatar)
                Container(
                  width: AppAppearance.layoutSize72,
                  height: AppAppearance.layoutSize72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: vehicleColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: AppAppearance.paletteBlack.withValues(alpha: 0.12),
                      width: AppAppearance.layoutSize2,
                    ),
                  ),
                  child: ClipOval(
                    child: Image(
                      image: avatar,
                      fit: BoxFit.cover,
                      width: AppAppearance.layoutSize72,
                      height: AppAppearance.layoutSize72,
                      errorBuilder: (context, error, stackTrace) =>
                          const FlutterLogo(size: AppAppearance.layoutSize40),
                    ),
                  ),
                )
              else
                Container(
                  width: AppAppearance.layoutSize72,
                  height: AppAppearance.layoutSize72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: vehicleColor,
                    border: Border.all(
                      color: AppAppearance.paletteBlack.withValues(alpha: 0.12),
                      width: AppAppearance.layoutSize2,
                    ),
                  ),
                  child: RemoteAssetImage(
                    assetPath: 'assets/icon/icone2/vehicle_car_front.webp',
                    fit: BoxFit.contain,
                    color: onVehicle,
                    colorBlendMode: BlendMode.srcIn,
                    semanticLabel: 'Veículo',
                  ),
                ),
              const SizedBox(height: AppAppearance.layoutSize6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ratingLabel,
                    style: const TextStyle(
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      fontSize: AppAppearance.fontSizeSmall,
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize2),
                  const Icon(
                    Icons.star_rounded,
                    size: AppAppearance.layoutSize15,
                    color: DriverColors.warning,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(width: AppAppearance.layoutSize16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  plate,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeHeading,
                    fontWeight: AppAppearance.fontWeightBlack,
                    letterSpacing: AppAppearance.letterSpacing1_5,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                Text(
                  vehicleLabel,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    color: DriverColors.muted,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      firstName,
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        color: onVehicle,
                        fontWeight: AppAppearance.fontWeightSemiBold,
                      ),
                    ),
                    const Text(
                      ' · ',
                      style: TextStyle(color: DriverColors.muted),
                    ),
                    Text(
                      '$_completedTrips trips',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        color: DriverColors.ink,
                        fontWeight: AppAppearance.fontWeightMedium,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Cabeçalho do perfil: foto do motorista (toque para trocar), nome e
  /// contato. A foto é opcional — sem foto mostra um ícone de placeholder.
  Widget _profileHeader(dynamic auth) {
    final avatar = avatarImageProvider(auth.user?.avatarUrl);
    return DriverProfileHeader(
      name: auth.user?.name ?? 'Motorista',
      subtitle: auth.user?.phone ?? auth.user?.email ?? '',
      avatar: avatar,
      uploading: _uploadingAvatar,
      onChangePhoto: _changeAvatar,
    );
  }

  /// Tela em código: usada enquanto o layout não existir no banco.
  /// Após salvar, o bloco do veículo vira um card estilo Uber (placa em
  /// destaque + modelo/cor), com botão para editar.
  List<Widget> _fixedBody(dynamic auth) => [
    _profileHeader(auth),
    const SizedBox(height: AppAppearance.layoutSize24),
    const Text('Seu veículo determina quais viagens você recebe.'),
    const SizedBox(height: AppAppearance.layoutSize16),
    if (_showVehicleCard) ...[
      _vehicleCard(auth),
      const SizedBox(height: AppAppearance.layoutSize12),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => setState(() => _editingVehicle = true),
          icon: const Icon(
            Icons.edit_rounded,
            size: AppAppearance.layoutSize18,
          ),
          label: const Text('Editar veículo'),
        ),
      ),
    ] else ...[
      VehicleFormFields(
        values: _vehicleForm,
        enabled: !_saving,
        showPlate: false,
        onChanged: (_) => setState(() {
          _plate.text = _vehicleForm.plate ?? _plate.text;
        }),
      ),
      // Placa espelha o formulário ligado (mantém controller p/ server-driven).
      TextFormField(
        controller: _plate,
        maxLength: 10,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Placa'),
        validator: (v) =>
            RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(v?.trim() ?? '')
            ? null
            : 'Informe uma placa válida',
      ),
    ],
    const SizedBox(height: AppAppearance.layoutSize16),
    TextFormField(
      controller: _bio,
      maxLength: 500,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Sobre você'),
    ),
    const SizedBox(height: AppAppearance.layoutSize16),
    FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(_saving ? 'Salvando…' : 'Salvar perfil e veículo'),
    ),
    const SizedBox(height: AppAppearance.layoutSize24),
    const AccountDeletionButton(),
  ];
}
