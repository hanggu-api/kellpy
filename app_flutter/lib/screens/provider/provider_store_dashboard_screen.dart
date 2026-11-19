import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../models/store.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/last_visited_route_service.dart';
import '../../services/store_service.dart';
import '../../services/support_service.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/app_ui/app_page_content.dart';
import '../../widgets/app_ui/app_date_time_picker.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/promotion_artwork.dart';

class ProviderStoreDashboardScreen extends StatefulWidget {
  const ProviderStoreDashboardScreen({
    super.key,
    this.service,
    this.preferredStoreId,
    this.skipStartupRouteRestore = false,
  });

  final StoreService? service;
  final String? preferredStoreId;
  final bool skipStartupRouteRestore;

  @override
  State<ProviderStoreDashboardScreen> createState() =>
      _ProviderStoreDashboardScreenState();
}

class _ProviderStoreDashboardScreenState
    extends State<ProviderStoreDashboardScreen> {
  static const _legacyInk = AppAppearance.colorFF241533;
  static const _legacyMuted = AppAppearance.colorFF71677A;
  static const _legacyBorder = AppAppearance.colorFFE9E2F0;
  static const _legacyBrand = AppAppearance.primary;
  static const _legacyBrandDeep = AppAppearance.primary;
  static const _legacyCanvas = AppAppearance.background;
  static const _pointTestAmountCents = 100;
  static const _pointTestDescription = 'Teste Point da loja';

  late final StoreService _service;
  late final bool _ownsService;
  final _merchantImagePicker = ImagePicker();
  final _promotionNameController = TextEditingController();
  final _promotionValueController = TextEditingController();
  final _money = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<StoreData> _stores = const [];
  List<StoreProduct> _products = const [];
  List<StoreOrderSummary> _orders = const [];
  List<StoreCategory> _categories = const [];
  List<StoreAppointment> _appointments = const [];
  List<StoreOffering> _services = const [];
  List<StoreProfessional> _professionals = const [];
  List<StoreAvailabilitySlot> _availability = const [];
  List<StorePromotion> _promotions = const [];
  StoreMerchantAnalytics? _analytics;
  StorePromotionAnalytics? _promotionAnalytics;
  StoreData? _store;
  StoreMercadoPagoStatus? _mercadoPagoStatus;
  StoreMercadoPagoPointStatus? _mercadoPagoPointStatus;
  StoreMercadoPagoPointDevices? _mercadoPagoPointDevices;
  Map<String, dynamic>? _storePointCharge;
  Timer? _storePointChargeTimer;
  bool _loadingStores = true;
  bool _loadingContent = false;
  bool _loadingAnalytics = false;
  bool _loadingPromotionAnalytics = false;
  bool _connectingMercadoPago = false;
  bool _connectingMercadoPagoPoint = false;
  bool _loadingMercadoPagoPointDevices = false;
  bool _savingMercadoPagoPointDevice = false;
  bool _activatingStoreMercadoPagoPointDevice = false;
  bool _creatingStorePointCharge = false;
  bool _refreshingStorePointCharge = false;
  bool _loadingStorePointCharge = false;
  bool _storePointChargeLookupFailed = false;
  bool _storePointChargeTimedOut = false;
  bool _startupRouteRestoreChecked = false;
  bool _savingProfileAvatar = false;
  bool _saving = false;
  int _selectedTab = 0;
  int _moreReturnTab = 0;
  String _analyticsPeriod = '7d';
  String _promotionAnalyticsPeriod = '7d';
  String? _error;
  String? _contentError;
  String? _analyticsError;
  String? _promotionAnalyticsError;
  String? _storePointChargeStoreId;
  String? _storePointChargeError;
  String? _storePointChargeErrorStoreId;
  String? _storePointChargeIdempotencyKey;
  DateTime? _storePointChargeStartedAt;

  bool get _isAndroidDashboard =>
      Theme.of(context).platform == TargetPlatform.android;

  Color get _ink => _isAndroidDashboard ? BrandColors.ink : _legacyInk;
  Color get _muted => _isAndroidDashboard ? BrandColors.muted : _legacyMuted;
  Color get _border =>
      _isAndroidDashboard ? BrandColors.inputBorder : _legacyBorder;
  Color get _brand => _isAndroidDashboard ? BrandColors.primary : _legacyBrand;
  Color get _brandDeep =>
      _isAndroidDashboard ? BrandColors.primary : _legacyBrandDeep;
  Color get _canvas =>
      _isAndroidDashboard ? BrandColors.background : _legacyCanvas;
  Color get _surface =>
      _isAndroidDashboard ? BrandColors.surface       : AppAppearance.background;
  Color get _brandContainer => _isAndroidDashboard
      ? BrandColors.primary.withValues(alpha: 0.1)
      : AppAppearance.neutralSurface;
  Color get _navigationIndicator => _isAndroidDashboard
      ? BrandColors.primary.withValues(alpha: 0.12)
      : AppAppearance.neutralSurface;
  Color get _panelAccent =>
      _isAndroidDashboard ? BrandColors.primary : AppAppearance.primary;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service =
        widget.service ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _loadStores();
  }

  @override
  void dispose() {
    _storePointChargeTimer?.cancel();
    _promotionNameController.dispose();
    _promotionValueController.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _loadStores() async {
    setState(() {
      _loadingStores = true;
      _error = null;
    });
    try {
      final stores = await _service.getManagedStores();
      if (!mounted) return;
      setState(() {
        _stores = stores;
        final selectedStoreId = _store?.id ?? widget.preferredStoreId;
        _store = stores.isEmpty
            ? null
            : stores.firstWhere(
                (store) => store.id == selectedStoreId,
                orElse: () => stores.first,
              );
        _loadingStores = false;
      });
      if (_store != null) await _loadStoreContent(_store!);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingStores = false;
        _error = _errorMessage(error);
      });
    }
  }

  Future<void> _loadStoreContent(StoreData store) async {
    setState(() {
      _loadingContent = true;
      _contentError = null;
      _mercadoPagoPointDevices = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        _service.getManagedProducts(store.id),
        _service.getManagedOrders(store.id),
        _service.getManagedStoreMercadoPagoStatus(store.id),
        _service.getManagedStoreMercadoPagoPointStatus(store.id),
        _service.getManagedCategories(store.id),
        _service.getManagedAppointments(store.id),
        _service.getManagedServices(store.id),
        _service.getManagedProfessionals(store.id),
        _service.getManagedAvailability(store.id, date: DateTime.now()),
        _service.getManagedPromotions(store.id),
        _service.getStoreAnalytics(store.id, period: _analyticsPeriod),
      ]);
      if (!mounted) return;
      setState(() {
        _products = results[0] as List<StoreProduct>;
        _orders = results[1] as List<StoreOrderSummary>;
        _mercadoPagoStatus = results[2] as StoreMercadoPagoStatus;
        _mercadoPagoPointStatus = results[3] as StoreMercadoPagoPointStatus;
        _categories = results[4] as List<StoreCategory>;
        _appointments = results[5] as List<StoreAppointment>;
        _services = results[6] as List<StoreOffering>;
        _professionals = results[7] as List<StoreProfessional>;
        _availability = results[8] as List<StoreAvailabilitySlot>;
        _promotions = results[9] as List<StorePromotion>;
        _analytics = results[10] as StoreMerchantAnalytics;
        _loadingContent = false;
      });
      if (_mercadoPagoPointStatus?.connected == true) {
        unawaited(_loadStorePendingPointCharge(store.id));
        unawaited(_loadStoreMercadoPagoPointDevices());
      }
      if (!_startupRouteRestoreChecked) {
        _startupRouteRestoreChecked = true;
        if (!widget.skipStartupRouteRestore) {
          unawaited(
            LastVisitedRouteService.instance.restoreAtHome(
              context,
              hasActiveOperation: _orders.any(
                (order) =>
                    !const {'COMPLETED', 'CANCELLED'}.contains(order.status),
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingContent = false;
        _contentError = _errorMessage(error);
      });
    }
  }

  Future<void> _loadAnalytics(StoreData store, {String? period}) async {
    final selectedPeriod = period ?? _analyticsPeriod;
    setState(() {
      _loadingAnalytics = true;
      _analyticsError = null;
    });
    try {
      final analytics = await _service.getStoreAnalytics(
        store.id,
        period: selectedPeriod,
      );
      if (!mounted) return;
      setState(() {
        _analyticsPeriod = selectedPeriod;
        _analytics = analytics;
        _loadingAnalytics = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingAnalytics = false;
        _analyticsError = _errorMessage(error);
      });
    }
  }

  Future<void> _loadPromotionAnalytics(
    StoreData store, {
    String? period,
  }) async {
    final selectedPeriod = period ?? _promotionAnalyticsPeriod;
    setState(() {
      _loadingPromotionAnalytics = true;
      _promotionAnalyticsError = null;
    });
    try {
      final analytics = await _service.getStorePromotionAnalytics(
        store.id,
        period: selectedPeriod,
      );
      if (!mounted) return;
      setState(() {
        _promotionAnalyticsPeriod = selectedPeriod;
        _promotionAnalytics = analytics;
        _loadingPromotionAnalytics = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingPromotionAnalytics = false;
        _promotionAnalyticsError = _errorMessage(error);
      });
    }
  }

  String _errorMessage(Object error) {
    if (error is StoreApiException) return error.message;
    return 'Não foi possível carregar os dados da loja. Tente novamente.';
  }

  Future<void> _selectStore(StoreData? store) async {
    if (store == null || store.id == _store?.id) return;
    setState(() {
      _store = store;
      _products = const [];
      _orders = const [];
    });
    await _loadStoreContent(store);
  }

  Future<void> _editProduct([StoreProduct? product]) async {
    final store = _store;
    if (store == null || _saving) return;
    final values = await showAppFullScreenBottomSheet<Map<String, Object?>>(
      context: context,
      backgroundColor: AppAppearance.surface,
      builder: (_) =>
          _ProductEditorSheet(product: product, categories: _categories),
    );
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final variantValues =
          (values.remove('variants') as List<Map<String, Object?>>?) ??
          const <Map<String, Object?>>[];
      await _service.saveManagedProduct(
        store.id,
        productId: product?.id,
        values: {...values, if (product == null) 'variants': variantValues},
      );
      if (product != null) {
        final existing = {
          for (final variant in product.variants.where((item) => item.active))
            variant.id: variant,
        };
        for (final variant in variantValues) {
          final variantId = variant['id'] as String?;
          if (variantId == null) {
            await _service.saveManagedVariant(
              store.id,
              product.id,
              values: variant..remove('id'),
            );
          } else {
            existing.remove(variantId);
            await _service.saveManagedVariant(
              store.id,
              product.id,
              variantId: variantId,
              values: variant..remove('id'),
            );
          }
        }
        for (final variant in existing.values) {
          await _service.deleteManagedVariant(store.id, product.id, variant.id);
        }
      }
      await _loadStoreContent(store);
      if (mounted) _showMessage('Produto salvo.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeProduct(StoreProduct product) async {
    final store = _store;
    if (store == null || _saving) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desativar produto?'),
        content: Text(
          '${product.name} deixará de aparecer no catálogo da loja.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Desativar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedProduct(store.id, product.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Produto desativado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editStore() async {
    final store = _store;
    if (store == null || _saving) return;
    final values = await showAppFullScreenBottomSheet<Map<String, Object?>>(
      context: context,
      backgroundColor: AppAppearance.surface,
      builder: (_) => _StoreEditorSheet(store: store),
    );
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final updated = await _service.updateManagedStore(store.id, values);
      if (!mounted) return;
      setState(() {
        _store = updated;
        _stores = [
          for (final item in _stores)
            if (item.id == updated.id) updated else item,
        ];
      });
      _showMessage('Dados da loja atualizados.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openStorefront() async {
    final store = _store;
    if (store == null || store.slug.trim().isEmpty) {
      _showMessage('A vitrine pública desta loja ainda não está disponível.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackendStorefrontPage(
          slug: store.slug,
          initialStore: store,
          storeService: _service,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }

  Future<ImageSource?> _chooseMerchantImageSource() =>
      showAppFullScreenBottomSheet<ImageSource>(
        context: context,
        backgroundColor: AppAppearance.surface,
        builder: (sheetContext) => AppBottomSheet(
          title: 'Atualizar imagem',
          child: Column(
            children: [
              Material(
                color: AppAppearance.paletteWhite,
                child: ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Tirar foto'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(ImageSource.camera),
                ),
              ),
              Material(
                color: AppAppearance.paletteWhite,
                child: ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Escolher da galeria'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(ImageSource.gallery),
                ),
              ),
            ],
          ),
        ),
      );

  Future<void> _updateStoreLogo() async {
    final store = _store;
    if (store == null || _saving) return;
    final source = await _chooseMerchantImageSource();
    if (source == null || !mounted) return;
    try {
      final file = await _merchantImagePicker.pickImage(
        source: source,
        imageQuality: 82,
        maxWidth: 1280,
        maxHeight: 1280,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final contentType = _imageContentTypeFor(file);
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('A imagem deve ter até 5 MB.');
      }
      if (contentType == null ||
          !const {
            'image/jpeg',
            'image/png',
            'image/webp',
          }.contains(contentType)) {
        throw const FormatException('Use uma imagem JPG, PNG ou WEBP.');
      }

      setState(() => _saving = true);
      final updated = await _service.uploadManagedStoreLogo(
        store.id,
        bytes: bytes,
        contentType: contentType,
      );
      if (!mounted) return;
      setState(() {
        _store = updated;
        _stores = [
          for (final item in _stores)
            if (item.id == updated.id) updated else item,
        ];
      });
      _showMessage('Imagem da loja atualizada.');
    } catch (error) {
      if (!mounted) return;
      final message = error is FormatException
          ? error.message
          : error is StoreApiException
          ? error.message
          : 'Não foi possível atualizar a imagem da loja.';
      _showMessage(message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editProfileAvatar() async {
    if (_savingProfileAvatar) return;
    final authProvider = context.read<AuthProvider>();
    final source = await _chooseMerchantImageSource();
    if (source == null || !mounted) return;
    try {
      final file = await _merchantImagePicker.pickImage(
        source: source,
        imageQuality: 60,
        maxWidth: 512,
        maxHeight: 512,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final contentType = _imageContentTypeFor(file);
      if (bytes.isEmpty ||
          contentType == null ||
          !const {
            'image/jpeg',
            'image/png',
            'image/webp',
          }.contains(contentType)) {
        throw const FormatException('Escolha uma imagem JPG, PNG ou WEBP.');
      }
      final dataUrl = 'data:$contentType;base64,${base64Encode(bytes)}';
      if (dataUrl.length > 800000) {
        throw const FormatException('A imagem deve ter até 600 KB.');
      }

      setState(() => _savingProfileAvatar = true);
      await authProvider.saveUserAvatar(dataUrl);
      if (mounted) _showMessage('Foto do perfil atualizada.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(
        error is FormatException
            ? error.message
            : 'Não foi possível atualizar a foto do perfil.',
      );
    } finally {
      if (mounted) setState(() => _savingProfileAvatar = false);
    }
  }

  Future<void> _advanceOrderStatus(StoreOrderSummary order) async {
    final store = _store;
    if (store == null || _saving) return;
    final nextStatus = _nextOrderStage(order);
    if (nextStatus == null) return;
    await _saveOrderStatus(store, order, nextStatus);
  }

  Future<void> _cancelOrder(StoreOrderSummary order) async {
    final store = _store;
    if (store == null || _saving || !_canCancelOrder(order)) return;
    final shouldCancel = await showAppConfirmationDialog(
      context: context,
      title: 'Cancelar pedido?',
      message:
          'O cliente será avisado. Só cancele se o pedido ainda não foi retirado.',
      confirmLabel: 'Cancelar pedido',
      isDestructive: true,
    );
    if (shouldCancel != true || !mounted) return;
    await _saveOrderStatus(store, order, 'CANCELLED');
  }

  Future<void> _saveOrderStatus(
    StoreData store,
    StoreOrderSummary order,
    String status,
  ) async {
    setState(() => _saving = true);
    try {
      await _service.updateManagedOrderStatus(store.id, order.id, status);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Pedido atualizado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmOrderPayment(StoreOrderSummary order) async {
    final store = _store;
    if (store == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar pagamento recebido?'),
        content: const Text(
          'Confirme somente depois de receber o dinheiro ou o pagamento na maquininha.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.confirmManagedOrderPayment(store.id, order.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Pagamento confirmado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _manageCouriers() async {
    final store = _store;
    if (store == null || _saving) return;
    final controller = TextEditingController();
    try {
      final couriers = await _service.getManagedStoreCouriers(store.id);
      if (!mounted) return;
      final shouldInvite = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Entregadores da loja'),
          content: SizedBox(
            width: AppAppearance.layoutSize420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (couriers.isEmpty)
                  const Text('Nenhum entregador vinculado.')
                else
                  ...couriers
                      .take(5)
                      .map(
                        (courier) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            courier['name']?.toString() ?? 'Entregador',
                          ),
                          subtitle: Text(
                            '${courier['email'] ?? ''} · ${courier['linkStatus'] ?? ''}',
                          ),
                        ),
                      ),
                const SizedBox(height: AppAppearance.layoutSize8),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'E-mail do entregador para convidar',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Fechar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enviar convite'),
            ),
          ],
        ),
      );
      if (shouldInvite != true || controller.text.trim().isEmpty) return;
      await _service.inviteStoreCourier(store.id, controller.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Convite enviado ao entregador.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _dispatchOrder(StoreOrderSummary order) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      final result = await _service.dispatchStoreOrder(store.id, order.id);
      if (!mounted) return;
      final pin = result['pickupPin'];
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Entrega despachada'),
          content: Text(
            'Convites enviados a ${result['courierCount'] ?? 0} entregador(es).\n'
            'PIN de retirada para entregar o pedido: ${pin ?? 'indisponível'}\n'
            'Frete integral do entregador: '
            '${_money.format(((result['courierFeeCents'] as num?)?.toInt() ?? 0) / 100)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Entendi'),
            ),
          ],
        ),
      );
      await _loadStoreContent(store);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _settleCourierFreight(StoreOrderSummary order) async {
    final store = _store;
    if (store == null || _saving) return;
    final method = await showAppFullScreenBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            const ListTile(title: Text('Como a loja pagou o frete?')),
            ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: const Text('Dinheiro'),
              onTap: () => Navigator.pop(context, 'CASH'),
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_2),
              title: const Text('Pix'),
              onTap: () => Navigator.pop(context, 'PIX'),
            ),
          ],
        ),
      ),
    );
    if (method == null) return;
    setState(() => _saving = true);
    try {
      await _service.settleStoreCourierFreight(store.id, order.id, method);
      await _loadStoreContent(store);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showPickupPin(StoreOrderSummary order) async {
    final store = _store;
    if (store == null) return;
    try {
      final pin = await _service.getStorePickupPin(store.id, order.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('PIN de retirada'),
          content: Text(
            'Informe este PIN ao entregador quando ele retirar o pedido.\n\n$pin',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_errorMessage(error))));
    }
  }

  Future<void> _connectStoreMercadoPago() async {
    final store = _store;
    final status = _mercadoPagoStatus;
    if (store == null || status == null || _connectingMercadoPago) return;
    if (!status.configured) {
      _showMessage(
        'Configure as credenciais Mercado Pago no Cloudflare Worker antes de conectar.',
      );
      return;
    }
    setState(() => _connectingMercadoPago = true);
    try {
      final authorizationUrl = await _service.connectManagedStoreMercadoPago(
        store.id,
      );
      final launched = await launchUrl(
        authorizationUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw const StoreApiException(
          'Não foi possível abrir a autorização do Mercado Pago.',
        );
      }
      if (mounted) {
        _showMessage(
          'Conclua a autorização no Mercado Pago e atualize o status.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _connectingMercadoPago = false);
    }
  }

  Future<void> _connectStoreMercadoPagoPoint() async {
    final store = _store;
    final status = _mercadoPagoPointStatus;
    if (store == null || status == null || _connectingMercadoPagoPoint) return;
    if (!status.configured) {
      _showMessage(
        'Configure as credenciais Mercado Pago Point no Cloudflare Worker antes de conectar.',
      );
      return;
    }
    setState(() => _connectingMercadoPagoPoint = true);
    try {
      final authorizationUrl = await _service
          .connectManagedStoreMercadoPagoPoint(store.id);
      final launched = await launchUrl(
        authorizationUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw const StoreApiException(
          'Não foi possível abrir a autorização do Mercado Pago Point.',
        );
      }
      if (mounted) {
        _showMessage(
          'Conclua a autorização da conta da loja no Mercado Pago e atualize o status.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _connectingMercadoPagoPoint = false);
    }
  }

  Future<void> _refreshStoreMercadoPagoPointStatus() async {
    final store = _store;
    if (store == null) return;
    try {
      final status = await _service.getManagedStoreMercadoPagoPointStatus(
        store.id,
      );
      if (mounted) {
        setState(() => _mercadoPagoPointStatus = status);
        if (status.connected) unawaited(_loadStoreMercadoPagoPointDevices());
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  Future<void> _loadStoreMercadoPagoPointDevices() async {
    final store = _store;
    if (store == null || _loadingMercadoPagoPointDevices) return;
    setState(() => _loadingMercadoPagoPointDevices = true);
    try {
      final devices = await _service.getManagedStoreMercadoPagoPointDevices(
        store.id,
      );
      if (mounted) setState(() => _mercadoPagoPointDevices = devices);
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingMercadoPagoPointDevices = false);
    }
  }

  Future<void> _selectStoreMercadoPagoPointDevice(String? deviceId) async {
    final store = _store;
    if (store == null || deviceId == null || _savingMercadoPagoPointDevice) {
      return;
    }
    setState(() => _savingMercadoPagoPointDevice = true);
    try {
      await _service.selectManagedStoreMercadoPagoPointDevice(
        store.id,
        deviceId,
      );
      if (mounted) {
        setState(() {
          _mercadoPagoPointStatus = StoreMercadoPagoPointStatus(
            configured: _mercadoPagoPointStatus?.configured ?? false,
            connected: true,
            pointReady: true,
            applicationFeeCents:
                _mercadoPagoPointStatus?.applicationFeeCents ?? 50,
            connectedAt: _mercadoPagoPointStatus?.connectedAt,
            pointDeviceId: deviceId,
            environment: _mercadoPagoPointStatus?.environment,
          );
          _mercadoPagoPointDevices = StoreMercadoPagoPointDevices(
            devices: _mercadoPagoPointDevices?.devices ?? const [],
            selectedDeviceId: deviceId,
          );
        });
        _showMessage('Maquininha Point da loja selecionada.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _savingMercadoPagoPointDevice = false);
    }
  }

  bool get _selectedStorePointTerminalIsPdv {
    final status = _mercadoPagoPointStatus;
    final devices = _mercadoPagoPointDevices;
    final selectedDeviceId = devices?.selectedDeviceId ?? status?.pointDeviceId;
    return status?.connected == true &&
        status?.pointReady == true &&
        selectedDeviceId != null &&
        devices?.devices.any(
              (device) =>
                  device.id == selectedDeviceId &&
                  device.operatingMode == 'PDV',
            ) ==
            true;
  }

  Future<void> _activateStoreMercadoPagoPointDevice() async {
    final store = _store;
    final selectedDeviceId =
        _mercadoPagoPointDevices?.selectedDeviceId ??
        _mercadoPagoPointStatus?.pointDeviceId;
    if (store == null ||
        selectedDeviceId == null ||
        _activatingStoreMercadoPagoPointDevice) {
      return;
    }

    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Ativar modo PDV?',
      message:
          'O modo PDV permite que o app envie cobranças para esta maquininha. '
          'Depois da ativação, será necessário desligar e ligar o terminal. '
          'A cobrança que já está pendente não deve ser enviada novamente.',
      confirmLabel: 'Ativar modo PDV',
      cancelLabel: 'Agora não',
      barrierDismissible: false,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _activatingStoreMercadoPagoPointDevice = true);
    try {
      final result = await _service.activateManagedStoreMercadoPagoPointDevice(
        store.id,
        selectedDeviceId,
      );
      if (!mounted) return;
      final devices = _mercadoPagoPointDevices;
      setState(() {
        if (devices != null) {
          _mercadoPagoPointDevices = StoreMercadoPagoPointDevices(
            devices: [
              for (final device in devices.devices)
                if (device.id == selectedDeviceId)
                  StoreMercadoPagoPointDevice(
                    id: device.id,
                    operatingMode: 'PDV',
                    storeId: device.storeId,
                    externalPosId: device.externalPosId,
                  )
                else
                  device,
            ],
            selectedDeviceId: selectedDeviceId,
          );
        }
      });
      if (result['restartMayBeRequired'] == true) {
        await showAppDialog<void>(
          context: context,
          title: const Text('Reinicie a maquininha'),
          content: const Text(
            'O Mercado Pago confirmou o modo PDV. Desligue e ligue a '
            'maquininha para aplicar a mudança. A cobrança que já está '
            'pendente pode aparecer depois do reinício; não envie outra.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Entendi'),
            ),
          ],
        );
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _activatingStoreMercadoPagoPointDevice = false);
      }
    }
  }

  Future<void> _createStorePointTestCharge() async {
    final store = _store;
    if (store == null ||
        _mercadoPagoPointStatus?.connected != true ||
        !_selectedStorePointTerminalIsPdv ||
        _isAnyStorePointChargePending ||
        _creatingStorePointCharge) {
      return;
    }

    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Enviar teste para a maquininha?',
      message:
          'Esta é uma cobrança real de R\$ 1,00. Se aprovada, o cartão será '
          'debitado e o valor será creditado na conta Mercado Pago da loja. '
          'Confirme somente se a maquininha selecionada estiver ligada.',
      confirmLabel: 'Enviar R\$ 1,00',
      cancelLabel: 'Não enviar',
      barrierDismissible: false,
    );
    if (confirmed != true || !mounted) return;

    if (_storePointCharge != null &&
        _storePointCharge?['paymentStatus'] != 'PENDING') {
      _storePointChargeTimer?.cancel();
      _storePointCharge = null;
      _storePointChargeStoreId = null;
      _storePointChargeIdempotencyKey = null;
    }

    setState(() {
      _creatingStorePointCharge = true;
      _storePointChargeError = null;
      _storePointChargeErrorStoreId = store.id;
      _storePointChargeStoreId = store.id;
      _storePointChargeStartedAt = DateTime.now();
      _storePointChargeTimedOut = false;
    });

    try {
      _storePointChargeIdempotencyKey ??=
          'store-point-test-${DateTime.now().microsecondsSinceEpoch}-'
          '${math.Random.secure().nextInt(0x7fffffff)}';
      final charge = await _service.createManagedStorePointCharge(
        store.id,
        amountCents: _pointTestAmountCents,
        description: _pointTestDescription,
        idempotencyKey: _storePointChargeIdempotencyKey!,
      );
      if (mounted) _applyStorePointCharge(store.id, charge);
    } catch (error) {
      if (mounted) {
        setState(() {
          _storePointChargeError = _errorMessage(error);
          _storePointChargeErrorStoreId = store.id;
        });
      }
    } finally {
      if (mounted) setState(() => _creatingStorePointCharge = false);
    }
  }

  Future<void> _loadStorePendingPointCharge(String storeId) async {
    if (_loadingStorePointCharge) return;
    setState(() {
      _loadingStorePointCharge = true;
      _storePointChargeLookupFailed = false;
    });
    try {
      final charge = await _service.getManagedStorePendingPointCharge(storeId);
      if (!mounted || _store?.id != storeId) return;
      if (charge != null) {
        _storePointChargeStartedAt = DateTime.now();
        _applyStorePointCharge(storeId, charge);
      } else {
        _storePointChargeTimer?.cancel();
        _storePointChargeTimer = null;
        _storePointChargeStartedAt = null;
        if (_storePointChargeStoreId == storeId &&
            _isAnyStorePointChargePending) {
          setState(() {
            _storePointCharge = null;
            _storePointChargeStoreId = null;
          });
        }
      }
      setState(() {
        _storePointChargeLookupFailed = false;
        if (_storePointChargeErrorStoreId == storeId) {
          _storePointChargeError = null;
          _storePointChargeErrorStoreId = null;
        }
      });
    } catch (error) {
      if (mounted && _store?.id == storeId) {
        setState(() {
          _storePointChargeLookupFailed = true;
          _storePointChargeError = _errorMessage(error);
          _storePointChargeErrorStoreId = storeId;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingStorePointCharge = false);
    }
  }

  void _applyStorePointCharge(String storeId, Map<String, dynamic> charge) {
    final isPending = charge['paymentStatus'] == 'PENDING';
    setState(() {
      _storePointCharge = charge;
      _storePointChargeStoreId = storeId;
      _storePointChargeError = null;
      _storePointChargeErrorStoreId = null;
      _storePointChargeLookupFailed = false;
      _storePointChargeTimedOut = false;
    });
    if (isPending) {
      _startStorePointChargePolling();
    } else {
      _storePointChargeTimer?.cancel();
      _storePointChargeTimer = null;
      _storePointChargeStartedAt = null;
      _storePointChargeIdempotencyKey = null;
    }
  }

  void _startStorePointChargePolling() {
    if (_storePointChargeTimer != null) return;
    _storePointChargeTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      final startedAt = _storePointChargeStartedAt;
      if (startedAt == null ||
          DateTime.now().difference(startedAt) >= const Duration(minutes: 5)) {
        _storePointChargeTimer?.cancel();
        _storePointChargeTimer = null;
        if (mounted) setState(() => _storePointChargeTimedOut = true);
        return;
      }
      unawaited(_refreshStorePointCharge());
    });
  }

  Future<void> _refreshStorePointCharge() async {
    final storeId = _storePointChargeStoreId;
    final chargeId = _storePointCharge?['chargeId'];
    if (storeId == null ||
        chargeId is! String ||
        _refreshingStorePointCharge ||
        !_isAnyStorePointChargePending) {
      return;
    }
    setState(() {
      _refreshingStorePointCharge = true;
      _storePointChargeError = null;
      _storePointChargeErrorStoreId = storeId;
    });
    try {
      final charge = await _service.getManagedStorePointCharge(
        storeId,
        chargeId,
      );
      if (mounted) _applyStorePointCharge(storeId, charge);
    } catch (error) {
      if (mounted) {
        setState(() {
          _storePointChargeError = _errorMessage(error);
          _storePointChargeErrorStoreId = storeId;
        });
      }
    } finally {
      if (mounted) setState(() => _refreshingStorePointCharge = false);
    }
  }

  bool get _isAnyStorePointChargePending =>
      _storePointCharge?['paymentStatus'] == 'PENDING';

  String _storePointChargeStatusLabel(String status) => switch (status) {
    'PAID' => 'Pagamento confirmado',
    'FAILED' => 'Pagamento recusado ou expirado',
    'REFUNDED' => 'Pagamento estornado',
    'DISPUTED' => 'Pagamento contestado',
    _ => 'Aguardando pagamento na maquininha',
  };

  Widget _storePointTestChargeSection(
    String storeId, {
    required bool canSendTestCharge,
    required String? operatingMode,
  }) {
    final charge = _storePointChargeStoreId == storeId
        ? _storePointCharge
        : null;
    final error = _storePointChargeErrorStoreId == storeId
        ? _storePointChargeError
        : null;
    final chargeStatus = charge?['paymentStatus'];
    final isPending = chargeStatus == 'PENDING';
    final hasAnotherPendingCharge =
        _isAnyStorePointChargePending && charge == null;
    final statusColor = chargeStatus == 'PAID'
        ? AppAppearance.colorFF17803D
        : isPending
        ? AppAppearance.colorFFB96800
        : AppAppearance.colorFFDC2626;
    final statusIcon = chargeStatus == 'PAID'
        ? Icons.check_circle_outline
        : isPending
        ? Icons.hourglass_top
        : Icons.error_outline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canSendTestCharge) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          Text(
            'O teste envia uma cobrança real de R\$ 1,00. O cliente precisa '
            'pagar na maquininha.',
            style: TextStyle(color: _muted),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed:
                  _creatingStorePointCharge ||
                      _isAnyStorePointChargePending ||
                      _refreshingStorePointCharge ||
                      _loadingStorePointCharge ||
                      _storePointChargeLookupFailed
                  ? null
                  : _createStorePointTestCharge,
              icon: _creatingStorePointCharge
                  ? const SizedBox(
                      width: AppAppearance.layoutSize18,
                      height: AppAppearance.layoutSize18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.point_of_sale_outlined),
              label: Text(
                _creatingStorePointCharge
                    ? 'Enviando para a maquininha...'
                    : 'Testar cobrança de R\$ 1,00',
              ),
            ),
          ),
        ],
        if (_loadingStorePointCharge)
          const Padding(
            padding: EdgeInsets.only(top: AppAppearance.spacing8),
            child: Text('Verificando se já existe uma cobrança pendente...'),
          ),
        if (_storePointChargeLookupFailed)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _loadingStorePointCharge
                  ? null
                  : () => _loadStorePendingPointCharge(storeId),
              icon: const Icon(Icons.refresh),
              label: const Text('Verificar cobrança pendente'),
            ),
          ),
        if (!canSendTestCharge && charge == null && !hasAnotherPendingCharge)
          Padding(
            padding: const EdgeInsets.only(top: AppAppearance.spacing8),
            child: Text(
              operatingMode == null
                  ? 'Carregue a lista de maquininhas para confirmar o modo PDV.'
                  : 'Ative o modo PDV e reinicie a maquininha antes de enviar uma cobrança.',
              style: TextStyle(color: _muted),
            ),
          ),
        if (hasAnotherPendingCharge) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            'Conclua ou atualize a cobrança pendente antes de enviar outra.',
            style: TextStyle(color: _muted),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _refreshingStorePointCharge
                  ? null
                  : _refreshStorePointCharge,
              icon: const Icon(Icons.refresh),
              label: const Text('Atualizar cobrança pendente'),
            ),
          ),
        ],
        if (charge != null) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
              border: Border.all(color: statusColor.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(statusIcon, color: statusColor),
                    const SizedBox(width: AppAppearance.layoutSize8),
                    Expanded(
                      child: Text(
                        _storePointChargeStatusLabel('$chargeStatus'),
                        style: TextStyle(
                          color: statusColor,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                    ),
                  ],
                ),
                if (isPending) ...[
                  const SizedBox(height: AppAppearance.layoutSize4),
                  Text(
                    canSendTestCharge
                        ? 'A cobrança está na maquininha. Pague nela e não '
                              'envie outra enquanto esta estiver pendente.'
                        : operatingMode == null
                        ? 'O modo da maquininha ainda não foi confirmado. '
                              'Carregue a lista de terminais antes de tentar '
                              'qualquer nova cobrança.'
                        : 'A maquininha ainda não está em modo PDV. Ative o '
                              'modo e reinicie o terminal. Esta cobrança já '
                              'está pendente; não a envie novamente.',
                  ),
                  if (_storePointChargeTimedOut)
                    const Padding(
                      padding: EdgeInsets.only(top: AppAppearance.spacing4),
                      child: Text(
                        'A atualização automática pausou. Confira o status '
                        'antes de tentar novamente.',
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _refreshingStorePointCharge
                          ? null
                          : _refreshStorePointCharge,
                      icon: _refreshingStorePointCharge
                          ? const SizedBox(
                              width: AppAppearance.layoutSize16,
                              height: AppAppearance.layoutSize16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      label: const Text('Atualizar cobrança'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.error_outline,
                color: AppAppearance.colorFFDC2626,
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              Expanded(
                child: Text(
                  error,
                  style: const TextStyle(color: AppAppearance.colorFFDC2626),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _editCategory([StoreCategory? category]) async {
    final store = _store;
    if (store == null || _saving) return;
    final result = await showDialog<_StoreCategoryEditResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog.fullscreen(
        child: _StoreCategoryEditorPage(
          category: category,
          initialOrder: _categories.length,
          storeType: store.type,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    var categorySaved = false;
    try {
      final savedCategory = await _service.saveManagedCategory(
        store.id,
        categoryId: category?.id,
        values: result.values,
      );
      categorySaved = true;
      final image = result.image;
      if (image != null) {
        await _service.uploadManagedCategoryImage(
          store.id,
          savedCategory.id,
          bytes: image.bytes,
          contentType: image.contentType,
        );
      }
      await _loadStoreContent(store);
      if (mounted) _showMessage('Categoria salva.');
    } catch (error) {
      if (mounted) {
        _showMessage(
          categorySaved
              ? 'Categoria salva, mas não foi possível enviar a imagem: '
                    '${_errorMessage(error)}'
              : _errorMessage(error),
        );
        if (categorySaved) await _loadStoreContent(store);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeCategory(StoreCategory category) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedCategory(store.id, category.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Categoria desativada.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editPromotion([StorePromotion? promotion]) async {
    final store = _store;
    if (store == null || _saving) return;
    if (_products.isEmpty) {
      _showMessage('Cadastre um produto antes de criar uma promoção.');
      return;
    }
    _promotionNameController.text = promotion?.name ?? '';
    _promotionValueController.text = promotion == null
        ? ''
        : promotion.discountType == 'PERCENT'
        ? '${promotion.discountValue}'
        : _moneyField(promotion.discountValue);
    var productId = promotion?.productId ?? _products.first.id;
    var discountType = promotion?.discountType ?? 'PERCENT';
    var startsAt = promotion?.startsAt ?? DateTime.now();
    var endsAt =
        promotion?.endsAt ?? DateTime.now().add(const Duration(days: 7));
    var active = promotion?.active ?? true;
    Future<void> pickStartDate(StateSetter setDialogState) async {
      final date = await showAppDatePicker(
        context: context,
        initialDate: startsAt,
        firstDate: DateTime.now().subtract(const Duration(days: 1)),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );
      if (date != null) {
        setDialogState(() {
          startsAt = DateTime(
            date.year,
            date.month,
            date.day,
            startsAt.hour,
            startsAt.minute,
          );
        });
      }
    }

    Future<void> pickEndDate(StateSetter setDialogState) async {
      final date = await showAppDatePicker(
        context: context,
        initialDate: endsAt,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );
      if (date != null) {
        setDialogState(() {
          endsAt = DateTime(
            date.year,
            date.month,
            date.day,
            endsAt.hour,
            endsAt.minute,
          );
        });
      }
    }

    final values = await showDialog<Map<String, Object?>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog.fullscreen(
        child: StatefulBuilder(
          builder: (context, setDialogState) => Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Fechar',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              title: Text(
                promotion == null ? 'Criar promoção' : 'Editar promoção',
              ),
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppAppearance.spacing16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: productId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Produto'),
                      items: [
                        for (final product in _products.where(
                          (item) => item.active,
                        ))
                          DropdownMenuItem(
                            value: product.id,
                            child: Text(
                              product.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => productId = value);
                        }
                      },
                    ),
                    TextField(
                      controller: _promotionNameController,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: 'Nome da promoção',
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: discountType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Tipo de desconto',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'PERCENT',
                          child: Text('Percentual'),
                        ),
                        DropdownMenuItem(
                          value: 'FIXED',
                          child: Text('Valor em reais'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => discountType = value);
                        }
                      },
                    ),
                    TextField(
                      controller: _promotionValueController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: discountType == 'PERCENT'
                            ? 'Desconto (%)'
                            : 'Desconto (R\$)',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Promoção ativa'),
                      value: active,
                      onChanged: (value) {
                        setDialogState(() => active = value);
                      },
                    ),
                    adaptiveDateTimeField(
                      context: context,
                      label: 'Início',
                      value: DateFormat('dd/MM/yyyy').format(startsAt),
                      icon: Icons.calendar_today_outlined,
                      onTap: () => pickStartDate(setDialogState),
                      nonAndroidField: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Início'),
                        subtitle: Text(
                          DateFormat('dd/MM/yyyy').format(startsAt),
                        ),
                        trailing: const Icon(Icons.calendar_today_outlined),
                        onTap: () => pickStartDate(setDialogState),
                      ),
                    ),
                    adaptiveDateTimeField(
                      context: context,
                      label: 'Término',
                      value: DateFormat('dd/MM/yyyy').format(endsAt),
                      icon: Icons.event_outlined,
                      onTap: () => pickEndDate(setDialogState),
                      nonAndroidField: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Término'),
                        subtitle: Text(DateFormat('dd/MM/yyyy').format(endsAt)),
                        trailing: const Icon(Icons.event_outlined),
                        onTap: () => pickEndDate(setDialogState),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing16,
                  AppAppearance.spacing8,
                  AppAppearance.spacing16,
                  AppAppearance.spacing16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Voltar'),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        final discountValue = discountType == 'PERCENT'
                            ? int.tryParse(
                                _promotionValueController.text.trim(),
                              )
                            : _parseMoneyOrNull(_promotionValueController.text);
                        Navigator.pop(context, {
                          'productId': productId,
                          'name': _promotionNameController.text.trim(),
                          'discountType': discountType,
                          'discountValue': discountValue ?? 0,
                          'startsAt': startsAt.toUtc().toIso8601String(),
                          'endsAt': endsAt.toUtc().toIso8601String(),
                          'active': active,
                        });
                      },
                      child: const Text('Salvar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (values == null || !mounted) return;
    final selectedProduct = _products.firstWhere(
      (item) => item.id == values['productId'],
    );
    final savedValues = Map<String, Object?>.from(values);
    final promotionName = savedValues['name'] as String;
    final artworkPromotion = StorePromotion(
      id: promotion?.id ?? '',
      productId: selectedProduct.id,
      productName: selectedProduct.name,
      name: promotionName,
      discountType: savedValues['discountType'] as String,
      discountValue: savedValues['discountValue'] as int,
      startsAt: DateTime.tryParse(savedValues['startsAt'] as String),
      endsAt: DateTime.tryParse(savedValues['endsAt'] as String),
      active: savedValues['active'] as bool,
    );
    setState(() => _saving = true);
    try {
      await _service.saveManagedPromotion(
        store.id,
        promotionId: promotion?.id,
        values: savedValues,
      );
      await _loadStoreContent(store);
      if (_selectedTab == 6) {
        await _loadPromotionAnalytics(store);
      }
      var promotionForArtwork = artworkPromotion;
      for (final savedPromotion in _promotions) {
        if ((promotion != null && savedPromotion.id == promotion.id) ||
            (savedPromotion.productId == artworkPromotion.productId &&
                savedPromotion.name == artworkPromotion.name)) {
          promotionForArtwork = savedPromotion;
          break;
        }
      }
      if (mounted) setState(() => _saving = false);
      if (mounted) {
        await _showPromotionArtwork(
          store,
          selectedProduct,
          promotionForArtwork,
        );
        if (mounted) {
          _showMessage('Promoção salva e arte pronta para compartilhar.');
        }
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showPromotionArtwork(
    StoreData store,
    StoreProduct product,
    StorePromotion promotion,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => PromotionArtworkPage(
        store: store,
        product: product,
        promotion: promotion,
        onDesignSaved: (design) async {
          if (promotion.id.isEmpty) {
            throw StateError('Não foi possível identificar a promoção salva.');
          }
          await _service.saveManagedPromotionArtworkDesign(
            store.id,
            promotion.id,
            design,
          );
          await _loadStoreContent(store);
        },
      ),
    ),
  );

  void _sharePromotionArtwork(StoreData store, StorePromotion promotion) {
    StoreProduct? product;
    for (final candidate in _products) {
      if (candidate.id == promotion.productId) {
        product = candidate;
        break;
      }
    }
    if (product == null) {
      _showMessage('O produto desta promoção não está mais disponível.');
      return;
    }
    _showPromotionArtwork(store, product, promotion);
  }

  Future<void> _setPromotionActive(
    StorePromotion promotion,
    bool active,
  ) async {
    final store = _store;
    final startsAt = promotion.startsAt;
    final endsAt = promotion.endsAt;
    if (store == null || _saving) return;
    if (startsAt == null || endsAt == null) {
      _showMessage('Não foi possível identificar a validade da promoção.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.saveManagedPromotion(
        store.id,
        promotionId: promotion.id,
        values: {
          'productId': promotion.productId,
          'name': promotion.name,
          'discountType': promotion.discountType,
          'discountValue': promotion.discountValue,
          'startsAt': startsAt.toUtc().toIso8601String(),
          'endsAt': endsAt.toUtc().toIso8601String(),
          'active': active,
        },
      );
      await _loadStoreContent(store);
      if (_selectedTab == 6) {
        await _loadPromotionAnalytics(store);
      }
      if (mounted) {
        _showMessage(active ? 'Promoção ativada.' : 'Promoção pausada.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removePromotion(StorePromotion promotion) async {
    final store = _store;
    if (store == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir promoção?'),
        content: const Text(
          'Ela será removida das ofertas, mas o histórico continuará '
          'disponível nas métricas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir e arquivar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedPromotion(store.id, promotion.id);
      await _loadStoreContent(store);
      if (_selectedTab == 6) {
        await _loadPromotionAnalytics(store);
      }
      if (mounted) _showMessage('Promoção arquivada; histórico mantido.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editService([StoreOffering? service]) async {
    final store = _store;
    if (store == null || _saving) return;
    final name = TextEditingController(text: service?.name ?? '');
    final description = TextEditingController(text: service?.description ?? '');
    final price = TextEditingController(
      text: service == null ? '' : _moneyField(service.priceCents),
    );
    final duration = TextEditingController(
      text: '${service?.durationMinutes ?? 30}',
    );
    String? professionalId = service?.professionalId;
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(service == null ? 'Novo serviço' : 'Editar serviço'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Nome'),
                ),
                TextField(
                  controller: description,
                  maxLength: 1000,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
                TextField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Preço (R\$)'),
                ),
                TextField(
                  controller: duration,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Duração (minutos)',
                  ),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: professionalId,
                  decoration: const InputDecoration(labelText: 'Profissional'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Sem profissional específico'),
                    ),
                    for (final item in _professionals)
                      DropdownMenuItem<String?>(
                        value: item.id,
                        child: Text(item.name),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => professionalId = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'name': name.text.trim(),
                'description': description.text.trim(),
                'priceCents': _parseMoneyOrNull(price.text) ?? -1,
                'durationMinutes': int.tryParse(duration.text.trim()) ?? -1,
                'professionalId': professionalId,
                'active': true,
              }),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    description.dispose();
    price.dispose();
    duration.dispose();
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.saveManagedService(
        store.id,
        serviceId: service?.id,
        values: values,
      );
      await _loadStoreContent(store);
      if (mounted) _showMessage('Serviço salvo.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editProfessional([StoreProfessional? professional]) async {
    final store = _store;
    if (store == null || _saving) return;
    final name = TextEditingController(text: professional?.name ?? '');
    final role = TextEditingController(text: professional?.role ?? '');
    final bio = TextEditingController(text: professional?.bio ?? '');
    final photo = TextEditingController(text: professional?.photoUrl ?? '');
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          professional == null ? 'Novo profissional' : 'Editar profissional',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: role,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Função'),
              ),
              TextField(
                controller: bio,
                maxLength: 1000,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Apresentação'),
              ),
              TextField(
                controller: photo,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Foto (URL HTTPS, opcional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'name': name.text.trim(),
              'role': role.text.trim(),
              'bio': bio.text.trim(),
              'photoUrl': photo.text.trim().isEmpty ? null : photo.text.trim(),
              'active': true,
            }),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    name.dispose();
    role.dispose();
    bio.dispose();
    photo.dispose();
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.saveManagedProfessional(
        store.id,
        professionalId: professional?.id,
        values: values,
      );
      await _loadStoreContent(store);
      if (mounted) _showMessage('Profissional salvo.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createAvailability() async {
    final store = _store;
    if (store == null || _saving) return;
    var date = DateTime.now();
    var start = const TimeOfDay(hour: 9, minute: 0);
    var end = const TimeOfDay(hour: 9, minute: 30);
    String? serviceId;
    String? professionalId;
    Future<void> pickDate(StateSetter setDialogState) async {
      final picked = await showAppDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 90)),
      );
      if (picked != null) setDialogState(() => date = picked);
    }

    Future<void> pickStartTime(StateSetter setDialogState) async {
      final picked = await showAppTimePicker(
        context: context,
        initialTime: start,
      );
      if (picked != null) setDialogState(() => start = picked);
    }

    Future<void> pickEndTime(StateSetter setDialogState) async {
      final picked = await showAppTimePicker(
        context: context,
        initialTime: end,
      );
      if (picked != null) setDialogState(() => end = picked);
    }

    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Adicionar horário'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                adaptiveDateTimeField(
                  context: context,
                  label: 'Data',
                  value: DateFormat('dd/MM/yyyy').format(date),
                  icon: Icons.calendar_today_outlined,
                  onTap: () => pickDate(setDialogState),
                  nonAndroidField: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Data'),
                    subtitle: Text(DateFormat('dd/MM/yyyy').format(date)),
                    trailing: const Icon(Icons.calendar_today_outlined),
                    onTap: () => pickDate(setDialogState),
                  ),
                ),
                adaptiveDateTimeField(
                  context: context,
                  label: 'Início',
                  value: start.format(context),
                  icon: Icons.access_time,
                  onTap: () => pickStartTime(setDialogState),
                  nonAndroidField: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Início'),
                    subtitle: Text(start.format(context)),
                    trailing: const Icon(Icons.access_time),
                    onTap: () => pickStartTime(setDialogState),
                  ),
                ),
                adaptiveDateTimeField(
                  context: context,
                  label: 'Término',
                  value: end.format(context),
                  icon: Icons.access_time,
                  onTap: () => pickEndTime(setDialogState),
                  nonAndroidField: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Término'),
                    subtitle: Text(end.format(context)),
                    trailing: const Icon(Icons.access_time),
                    onTap: () => pickEndTime(setDialogState),
                  ),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: serviceId,
                  decoration: const InputDecoration(labelText: 'Serviço'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Atendimento geral'),
                    ),
                    for (final item in _services)
                      DropdownMenuItem<String?>(
                        value: item.id,
                        child: Text(item.name),
                      ),
                  ],
                  onChanged: (value) => setDialogState(() => serviceId = value),
                ),
                DropdownButtonFormField<String?>(
                  initialValue: professionalId,
                  decoration: const InputDecoration(labelText: 'Profissional'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Qualquer profissional'),
                    ),
                    for (final item in _professionals)
                      DropdownMenuItem<String?>(
                        value: item.id,
                        child: Text(item.name),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => professionalId = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'date':
                    '${date.year.toString().padLeft(4, '0')}-'
                    '${date.month.toString().padLeft(2, '0')}-'
                    '${date.day.toString().padLeft(2, '0')}',
                'startTime':
                    '${start.hour.toString().padLeft(2, '0')}:'
                    '${start.minute.toString().padLeft(2, '0')}',
                'endTime':
                    '${end.hour.toString().padLeft(2, '0')}:'
                    '${end.minute.toString().padLeft(2, '0')}',
                'serviceId': serviceId,
                'professionalId': professionalId,
              }),
              child: const Text('Salvar horário'),
            ),
          ],
        ),
      ),
    );
    if (values == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.createManagedAvailability(store.id, values: values);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Horário adicionado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeAvailability(StoreAvailabilitySlot slot) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedAvailability(store.id, slot.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Horário removido.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeService(StoreOffering service) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedService(store.id, service.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Serviço desativado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeProfessional(StoreProfessional professional) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedProfessional(store.id, professional.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Profissional desativado.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editPersonalData() async {
    final user = context.read<AuthProvider>().user;
    if (user == null) return;
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _StoreOwnerPersonalDataDialog(user: user),
    );
    if (values == null || !mounted) return;
    try {
      await context.read<AuthProvider>().updateProfile(
        name: values['name']!,
        phone: values['phone'],
        email: values['email'],
      );
      if (mounted) _showMessage('Dados pessoais atualizados.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  Future<void> _changePassword() async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _StoreOwnerPasswordDialog(),
    );
    if (values == null || !mounted) return;
    try {
      await context.read<AuthProvider>().changePassword(
        currentPassword: values['currentPassword']!,
        newPassword: values['newPassword']!,
      );
      if (mounted) context.go('/login');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _StoreOwnerLogoutPage(),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  Future<void> _openSupport() async {
    final subject = TextEditingController();
    final message = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Falar com suporte'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: subject,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Assunto'),
              ),
              TextField(
                controller: message,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Como podemos ajudar?',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (send != true || !mounted) {
      subject.dispose();
      message.dispose();
      return;
    }
    try {
      await SupportService(
        () => context.read<AuthProvider>().token,
      ).createTicket(
        subject: subject.text.trim(),
        message: message.text.trim(),
      );
      if (mounted) _showMessage('Solicitação enviada ao suporte.');
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      subject.dispose();
      message.dispose();
    }
  }

  void _selectTab(int tab) {
    if (_selectedTab == tab) return;
    setState(() => _selectedTab = tab);
    if (tab == 2 && _store != null) {
      _loadAnalytics(_store!);
    }
    if (tab == 6 && _store != null) {
      _loadPromotionAnalytics(_store!);
    }
  }

  void _openMoreDetail(int tab) {
    if (!_isAndroidDashboard) {
      if (tab == 6) _moreReturnTab = 3;
      _selectTab(tab);
      return;
    }
    final currentTab = _selectedTab;
    setState(() {
      if (currentTab != 2 && currentTab != 4) {
        _moreReturnTab = currentTab;
      }
      _selectedTab = tab;
    });
    if (tab == 2 && _store != null) _loadAnalytics(_store!);
    if (tab == 6 && _store != null) _loadPromotionAnalytics(_store!);
  }

  void _handleNavigationSelection(int index) {
    if (!_isAndroidDashboard) {
      _selectTab(index);
      return;
    }
    _selectTab(switch (index) {
      0 => 0,
      1 => 1,
      2 => 3,
      _ => 5,
    });
  }

  int get _navigationSelectedIndex {
    if (!_isAndroidDashboard) return _selectedTab == 6 ? 3 : _selectedTab;
    return switch (_selectedTab) {
      0 => 0,
      1 => 1,
      3 => 2,
      _ => 3,
    };
  }

  List<NavigationDestination> get _currentNavigationDestinations =>
      _isAndroidDashboard
      ? _androidNavigationDestinations
      : _navigationDestinations;

  void _returnFromMoreDetail() => _selectTab(_moreReturnTab);

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final wideLayout = MediaQuery.sizeOf(context).width >= 1000;
    final baseTheme = Theme.of(context);
    final destinations = _currentNavigationDestinations;
    final theme = baseTheme.copyWith(
      colorScheme: baseTheme.colorScheme.copyWith(
        primary: _brand,
        onPrimary: AppAppearance.paletteWhite,
        secondary: _brand,
        surface: _isAndroidDashboard ? BrandColors.surface : null,
        onSurface: _ink,
        onSurfaceVariant: _muted,
        outline: _border,
      ),
      scaffoldBackgroundColor: _canvas,
    );
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: _canvas,
        appBar: _selectedTab == 0
            ? null
            : AppBar(
                backgroundColor: AppAppearance.surface,
                foregroundColor: _ink,
                leading:
                    (_isAndroidDashboard &&
                            (_selectedTab == 2 || _selectedTab == 4)) ||
                        _selectedTab == 6
                    ? IconButton(
                        tooltip: 'Voltar',
                        onPressed: _returnFromMoreDetail,
                        icon: const Icon(Icons.arrow_back_rounded),
                      )
                    : null,
                title: Text(switch (_selectedTab) {
                  1 => 'Pedidos',
                  2 => 'Relatórios',
                  3 => 'Loja',
                  4 => _isAndroidDashboard ? 'Conta e suporte' : 'Suporte',
                  5 => 'Mais opções',
                  6 => 'Painel de promoções',
                  _ => 'Suporte',
                }, style: TextStyle(fontWeight: AppAppearance.fontWeightBold)),
                actions: [
                  if (store != null && _selectedTab == 3)
                    IconButton(
                      tooltip: 'Entregadores da loja',
                      onPressed: _manageCouriers,
                      icon: const Icon(Icons.delivery_dining_outlined),
                    ),
                  if (store != null && _selectedTab == 3)
                    IconButton(
                      tooltip: 'Configurações da loja',
                      onPressed: _editStore,
                      icon: const Icon(Icons.tune),
                    ),
                  if (_selectedTab != 4 && _selectedTab != 5)
                    IconButton(
                      tooltip: 'Atualizar',
                      onPressed: _loadingStores
                          ? null
                          : _selectedTab == 6 && store != null
                          ? () => _loadPromotionAnalytics(store)
                          : _loadStores,
                      icon: const Icon(Icons.refresh),
                    ),
                ],
              ),
        body: ColoredBox(
          color: _canvas,
          child: SafeArea(
            top: _selectedTab == 0,
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final content = Center(
                  child: AppPageContent(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: wideLayout ? 1120 : 760,
                      ),
                      child: SizedBox(
                        height: constraints.maxHeight,
                        child: _buildBody(store),
                      ),
                    ),
                  ),
                );
                if (!wideLayout) return content;
                return Row(
                  children: [
                    NavigationRail(
                      backgroundColor: AppAppearance.surface,
                      selectedIndex: _navigationSelectedIndex,
                      onDestinationSelected: _handleNavigationSelection,
                      labelType: NavigationRailLabelType.all,
                      indicatorColor: _navigationIndicator,
                      destinations: destinations
                          .map(
                            (destination) => NavigationRailDestination(
                              icon: destination.icon,
                              selectedIcon: destination.selectedIcon,
                              label: Text(destination.label),
                            ),
                          )
                          .toList(growable: false),
                    ),
                    Expanded(child: content),
                  ],
                );
              },
            ),
          ),
        ),
        bottomNavigationBar: wideLayout
            ? null
            : NavigationBar(
                backgroundColor: AppAppearance.surface,
                indicatorColor: _navigationIndicator,
                selectedIndex: _navigationSelectedIndex,
                onDestinationSelected: _handleNavigationSelection,
                destinations: destinations,
              ),
      ),
    );
  }

  static const _navigationDestinations = [
    NavigationDestination(
      label: 'Início',
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
    ),
    NavigationDestination(
      label: 'Pedidos',
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long_rounded),
    ),
    NavigationDestination(
      label: 'Relatórios',
      icon: Icon(Icons.bar_chart_outlined),
      selectedIcon: Icon(Icons.bar_chart_rounded),
    ),
    NavigationDestination(
      label: 'Loja',
      icon: Icon(Icons.storefront_outlined),
      selectedIcon: Icon(Icons.storefront_rounded),
    ),
    NavigationDestination(
      label: 'Suporte',
      icon: Icon(Icons.help_outline_rounded),
      selectedIcon: Icon(Icons.help_rounded),
    ),
  ];

  static const _androidNavigationDestinations = [
    NavigationDestination(
      label: 'Início',
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
    ),
    NavigationDestination(
      label: 'Pedidos',
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long_rounded),
    ),
    NavigationDestination(
      label: 'Loja',
      icon: Icon(Icons.storefront_outlined),
      selectedIcon: Icon(Icons.storefront_rounded),
    ),
    NavigationDestination(
      label: 'Mais',
      icon: Icon(Icons.grid_view_rounded),
      selectedIcon: Icon(Icons.apps_rounded),
    ),
  ];

  Widget _merchantActionCard({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) => Material(
    color: AppAppearance.neutralSurface,
    borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 144),
        padding: const EdgeInsets.all(AppAppearance.spacing14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
          border: Border.all(color: BrandColors.inputBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppAppearance.neutralSurface,
                borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
              ),
              child: SizedBox(
                width: AppAppearance.layoutSize44,
                height: AppAppearance.layoutSize44,
                child: Icon(icon, color: BrandColors.primary),
              ),
            ),
            const SizedBox(height: AppAppearance.spacing10),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: BrandColors.ink,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing4),
            Text(
              subtitle,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: BrandColors.muted,
                height: AppAppearance.layoutSize1_3,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _merchantActionGrid(List<Widget> actions) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900
          ? 4
          : constraints.maxWidth >= 560
          ? 3
          : 2;
      const gap = AppAppearance.spacing12;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final action in actions) SizedBox(width: width, child: action),
        ],
      );
    },
  );

  Widget _merchantHomeHeader(StoreData store) {
    if (_isAndroidDashboard) return _androidMerchantHomeHeader(store);
    final logo = store.logoImage;
    final address = [
      store.location.address,
      store.location.city,
      store.location.state,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppAppearance.spacing20,
        AppAppearance.spacing12,
        AppAppearance.spacing20,
        AppAppearance.spacing20,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_brand, _brandDeep],
        ),
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(AppAppearance.radiusLargePlus),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: AppAppearance.paletteWhite,
                size: AppAppearance.layoutSize30,
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MoveMais',
                      style: TextStyle(
                        color: AppAppearance.paletteWhite,
                        fontSize: AppAppearance.fontSizeDisplaySmall,
                        height: AppAppearance.layoutSize1_05,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    Text(
                      'Conectando você ao seu cliente',
                      style: TextStyle(
                        color: AppAppearance.colorFFE8DAFF,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Atualizar painel',
                onPressed: _loadingStores ? null : _loadStores,
                color: AppAppearance.paletteWhite,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize18),
          Row(
            children: [
              ClipOval(
                child: Container(
                  width: AppAppearance.layoutSize58,
                  height: AppAppearance.layoutSize58,
                  color: AppAppearance.paletteWhite,
                  child: logo == null
                      ? Icon(
                          Icons.storefront_rounded,
                          color: _brand,
                          size: AppAppearance.layoutSize30,
                        )
                      : Image.network(
                          logo,
                          fit: BoxFit.cover,
                          cacheWidth: 174,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.storefront_rounded,
                            color: AppAppearance.primary,
                            size: AppAppearance.layoutSize30,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: AppAppearance.layoutSize12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            store.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.paletteWhite,
                              fontSize: AppAppearance.fontSizeBodyLarge,
                              fontWeight: AppAppearance.fontWeightExtraBold,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize5),
                        const Icon(
                          Icons.verified_rounded,
                          size: AppAppearance.layoutSize17,
                          color: AppAppearance.colorFF73D89F,
                        ),
                      ],
                    ),
                    if (address.isNotEmpty)
                      Text(
                        address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppAppearance.colorFFE8DAFF,
                          fontSize: AppAppearance.fontSizeCaptionSmall,
                          height: AppAppearance.layoutSize1_25,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              TextButton(
                onPressed: () => _selectTab(3),
                style: AppAppearance.textButtonStyle(
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size(
                    AppAppearance.layoutSize48,
                    AppAppearance.layoutSize48,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing12,
                  ),
                  side: const BorderSide(
                    color: AppAppearance.mapExtraRouteBorderColor,
                  ),
                ),
                child: const Text('Gerenciar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _androidMerchantHomeHeader(StoreData store) {
    final address = [
      store.location.address,
      store.location.city,
      store.location.state,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    final logo = store.logoImage;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppAppearance.spacing16,
        AppAppearance.spacing12,
        AppAppearance.spacing16,
        AppAppearance.spacing0,
      ),
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
        border: Border.all(color: BrandColors.inputBorder),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
            child: Material(
              color: AppAppearance.neutralSurface,
              child: Semantics(
                button: true,
                label: 'Atualizar imagem da loja',
                child: InkWell(
                  key: const ValueKey('merchant-store-logo-edit'),
                  onTap: _saving ? null : _updateStoreLogo,
                  child: SizedBox(
                    width: AppAppearance.layoutSize56,
                    height: AppAppearance.layoutSize56,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (logo == null)
                          const Icon(
                            Icons.storefront_rounded,
                            color: BrandColors.primary,
                            size: AppAppearance.layoutSize30,
                          )
                        else
                          Image.network(
                            logo,
                            fit: BoxFit.cover,
                            cacheWidth: 168,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.storefront_rounded,
                              color: BrandColors.primary,
                              size: AppAppearance.layoutSize30,
                            ),
                          ),
                        Positioned(
                          right: AppAppearance.spacing2,
                          bottom: AppAppearance.spacing2,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: BrandColors.surface,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: BrandColors.inputBorder,
                                ),
                              ),
                              child: SizedBox(
                                width: AppAppearance.layoutSize24,
                                height: AppAppearance.layoutSize24,
                                child: Icon(
                                  _saving
                                      ? Icons.hourglass_top_rounded
                                      : Icons.photo_camera_outlined,
                                  color: BrandColors.primary,
                                  size: AppAppearance.layoutSize14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppAppearance.spacing12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Painel da loja',
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(color: BrandColors.muted),
                ),
                Text(
                  store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: BrandColors.ink,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                if (address.isNotEmpty)
                  Text(
                    address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: BrandColors.muted),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Atualizar painel',
            onPressed: _loadingStores ? null : _loadStores,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _homeMetricCard({
    required String title,
    required String value,
    required IconData icon,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 100),
      padding: const EdgeInsets.fromLTRB(
        AppAppearance.spacing10,
        AppAppearance.spacing12,
        AppAppearance.spacing10,
        AppAppearance.spacing10,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: AppAppearance.layoutSize20, color: foreground),
          const SizedBox(height: AppAppearance.layoutSize7),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: AppAppearance.fontSizeTitle,
              height: AppAppearance.layoutSize1_1,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize3),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: AppAppearance.fontSizeMicro,
              height: AppAppearance.layoutSize1_15,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _promotionHighlight() {
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing14),
      decoration: BoxDecoration(
        color: _brandContainer,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 390;
          final message = Row(
            children: [
              Icon(
                Icons.campaign_rounded,
                color: _brand,
                size: AppAppearance.layoutSize40,
              ),
              const SizedBox(width: AppAppearance.layoutSize10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Destaque seu negócio',
                      style: TextStyle(
                        color: _ink,
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    SizedBox(height: AppAppearance.layoutSize3),
                    Text(
                      'Crie descontos para atrair mais clientes.',
                      style: TextStyle(
                        color: _muted,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        height: AppAppearance.layoutSize1_25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          final button = FilledButton(
            onPressed: _saving ? null : () => _editPromotion(),
            style: AppAppearance.filledButtonStyle(
              backgroundColor: _brand,
              foregroundColor: AppAppearance.paletteWhite,
              minimumSize: const Size(
                AppAppearance.layoutSize48,
                AppAppearance.layoutSize48,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing12,
              ),
            ),
            child: const Text('Criar promoção'),
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                message,
                const SizedBox(height: AppAppearance.layoutSize10),
                Align(alignment: Alignment.centerRight, child: button),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: message),
              const SizedBox(width: AppAppearance.layoutSize8),
              button,
            ],
          );
        },
      ),
    );
  }

  Widget _storeQuickLink(StoreData store) {
    final address = [
      store.location.address,
      store.location.city,
      store.location.state,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing14),
      decoration: BoxDecoration(
        color: _brandContainer,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 390;
          final info = Row(
            children: [
              Icon(
                Icons.storefront_rounded,
                color: _brand,
                size: AppAppearance.layoutSize34,
              ),
              const SizedBox(width: AppAppearance.layoutSize10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sua loja',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _ink,
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    Text(
                      address.isEmpty
                          ? 'Mantenha os dados da loja atualizados.'
                          : address,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _muted,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        height: AppAppearance.layoutSize1_25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          final button = OutlinedButton(
            onPressed: () => _selectTab(3),
            style: AppAppearance.outlinedButtonStyle(
              foregroundColor: _brand,
              minimumSize: const Size(
                AppAppearance.layoutSize48,
                AppAppearance.layoutSize48,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing10,
              ),
              side: BorderSide(color: _brand),
            ),
            child: const Text('Gerenciar loja'),
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: AppAppearance.layoutSize8),
                Align(alignment: Alignment.centerRight, child: button),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: AppAppearance.layoutSize8),
              button,
            ],
          );
        },
      ),
    );
  }

  Widget _buildHomeTab(StoreData store) {
    final analytics = _analytics;
    final activeOrders = _orders.where(_isActiveOrder).toList(growable: false);
    final pendingOrders = activeOrders.length;
    final pendingAppointments = _appointments
        .where((appointment) => appointment.status == 'PENDING')
        .length;
    return RefreshIndicator(
      color: _brand,
      onRefresh: () => _loadStoreContent(store),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing0,
          AppAppearance.spacing0,
          AppAppearance.spacing0,
          AppAppearance.spacing24,
        ),
        children: [
          _merchantHomeHeader(store),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing14,
                    vertical: AppAppearance.spacing12,
                  ),
                  decoration: BoxDecoration(
                    color: AppAppearance.paletteWhite,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusCardSmall,
                    ),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.circle,
                        color: store.status == 'active'
                            ? AppAppearance.colorFF19A66A
                            : AppAppearance.colorFFEA9B20,
                        size: AppAppearance.layoutSize13,
                      ),
                      const SizedBox(width: AppAppearance.layoutSize9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.status == 'active'
                                  ? 'Loja ativa'
                                  : 'Atendimento pausado',
                              style: TextStyle(
                                color: store.status == 'active'
                                    ? AppAppearance.colorFF188453
                                    : AppAppearance.colorFFB96800,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                fontSize: AppAppearance.fontSizeSmall,
                              ),
                            ),
                            Text(
                              store.status == 'active'
                                  ? 'Sua loja está visível para os clientes.'
                                  : 'A vitrine não está recebendo pedidos.',
                              style: TextStyle(
                                color: _muted,
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('merchant-view-storefront'),
                        onPressed: _openStorefront,
                        child: const Text('Ver loja'),
                      ),
                    ],
                  ),
                ),
                if (_isAndroidDashboard) ...[
                  const SizedBox(height: AppAppearance.spacing20),
                  Text(
                    'Atalhos rápidos',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: BrandColors.ink,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing10),
                  _merchantActionGrid([
                    _merchantActionCard(
                      key: const ValueKey('merchant-action-orders'),
                      icon: Icons.receipt_long_rounded,
                      title: 'Pedidos',
                      subtitle: 'Aceite e acompanhe os pedidos dos clientes.',
                      onTap: () => _selectTab(1),
                    ),
                    _merchantActionCard(
                      key: const ValueKey('merchant-action-store'),
                      icon: Icons.storefront_rounded,
                      title: 'Organizar loja',
                      subtitle: 'Edite produtos, dados e horários.',
                      onTap: () => _selectTab(3),
                    ),
                    _merchantActionCard(
                      key: const ValueKey('merchant-action-couriers'),
                      icon: Icons.delivery_dining_rounded,
                      title: 'Entregadores',
                      subtitle: 'Convide e gerencie a equipe de entrega.',
                      onTap: _manageCouriers,
                    ),
                    _merchantActionCard(
                      key: const ValueKey('merchant-action-reports'),
                      icon: Icons.bar_chart_rounded,
                      title: 'Relatórios',
                      subtitle: 'Confira vendas e desempenho da loja.',
                      onTap: () => _openMoreDetail(2),
                    ),
                  ]),
                ],
                const SizedBox(height: AppAppearance.layoutSize14),
                _sectionHeader('Resumo de hoje'),
                if (_analyticsError != null)
                  _MessageState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Indicadores indisponíveis',
                    message: _analyticsError!,
                    actionLabel: 'Tentar novamente',
                    onAction: () => _loadAnalytics(store),
                  )
                else if (_loadingAnalytics && analytics == null)
                  Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing20),
                    child: Center(
                      child: CircularProgressIndicator(color: _brand),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 360 ? 2 : 4;
                      final gap = 8.0;
                      final width =
                          (constraints.maxWidth - gap * (columns - 1)) /
                          columns;
                      final items = [
                        _homeMetricCard(
                          title: 'Faturamento hoje',
                          value: _money.format(
                            (analytics?.todayRevenueCents ?? 0) / 100,
                          ),
                          icon: Icons.payments_rounded,
                          background: _brandContainer,
                          foreground: _brand,
                        ),
                        _homeMetricCard(
                          title: 'Pedidos hoje',
                          value: '${analytics?.todayOrders ?? 0}',
                          icon: Icons.shopping_cart_rounded,
                          background: AppAppearance.colorFFFFEBD8,
                          foreground: AppAppearance.colorFFB96800,
                        ),
                        _homeMetricCard(
                          title: 'Em andamento',
                          value: '${pendingOrders + pendingAppointments}',
                          icon: Icons.local_shipping_rounded,
                          background: AppAppearance.colorFFE1F4E7,
                          foreground: AppAppearance.colorFF16834F,
                        ),
                        _homeMetricCard(
                          title: 'Avaliação (${analytics?.ratingCount ?? 0})',
                          value: analytics?.ratingAvg == null
                              ? '—'
                              : analytics!.ratingAvg!.toStringAsFixed(1),
                          icon: Icons.star_rounded,
                          background: AppAppearance.colorFFE1E9FF,
                          foreground: AppAppearance.colorFF2456C5,
                        ),
                      ];
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final item in items)
                            SizedBox(width: width, child: item),
                        ],
                      );
                    },
                  ),
                const SizedBox(height: AppAppearance.layoutSize14),
                _promotionHighlight(),
                const SizedBox(height: AppAppearance.layoutSize20),
                _sectionHeader(
                  'Desempenho recente',
                  actionLabel: 'Relatórios',
                  onAction: () => _openMoreDetail(2),
                ),
                _salesBars(analytics?.salesByDay ?? const []),
                const SizedBox(height: AppAppearance.layoutSize18),
                _sectionHeader(
                  'Pedidos em andamento',
                  actionLabel: 'Ver todos',
                  onAction: () => _selectTab(1),
                ),
                if (activeOrders.isEmpty)
                  const _EmptyPanel(
                    title: 'Nenhum pedido em andamento',
                    message:
                        'Quando um cliente pedir, o acompanhamento aparecerá aqui.',
                  )
                else
                  for (final order in activeOrders.take(3))
                    _OrderTile(
                      order: order,
                      money: _money,
                      onAdvance: _saving
                          ? null
                          : () => _advanceOrderStatus(order),
                      onCancel: _saving ? null : () => _cancelOrder(order),
                      onConfirmPayment: _saving
                          ? null
                          : () => _confirmOrderPayment(order),
                      onDispatch: _saving ? null : () => _dispatchOrder(order),
                      onSettleCourierFreight: _saving
                          ? null
                          : () => _settleCourierFreight(order),
                      onViewPickupPin: () => _showPickupPin(order),
                    ),
                if (pendingAppointments > 0) ...[
                  const SizedBox(height: AppAppearance.layoutSize8),
                  _sectionHeader(
                    'Agendamentos aguardando aprovação',
                    actionLabel: 'Analisar',
                    onAction: () => _selectTab(1),
                  ),
                  for (final appointment
                      in _appointments
                          .where((item) => item.status == 'PENDING')
                          .take(2))
                    _merchantAppointmentTile(appointment),
                ],
                const SizedBox(height: AppAppearance.layoutSize8),
                _storeQuickLink(store),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMoreTab() => ListView(
    padding: const EdgeInsets.fromLTRB(
      AppAppearance.spacing16,
      AppAppearance.spacing20,
      AppAppearance.spacing16,
      AppAppearance.spacing28,
    ),
    children: [
      Text(
        'Acesse relatórios, sua conta e a ajuda da loja.',
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: BrandColors.muted),
      ),
      const SizedBox(height: AppAppearance.spacing18),
      _merchantActionGrid([
        _merchantActionCard(
          key: const ValueKey('merchant-more-promotions'),
          icon: Icons.local_offer_rounded,
          title: 'Painel de promoções',
          subtitle: 'Gerencie ofertas e acompanhe resultados.',
          onTap: () => _openMoreDetail(6),
        ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-reports'),
          icon: Icons.insights_rounded,
          title: 'Relatórios',
          subtitle: 'Vendas, produtos e horários de maior movimento.',
          onTap: () => _openMoreDetail(2),
        ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-account'),
          icon: Icons.manage_accounts_rounded,
          title: 'Conta e suporte',
          subtitle: 'Dados pessoais, segurança e ajuda para sua loja.',
          onTap: () => _openMoreDetail(4),
        ),
      ]),
    ],
  );

  Widget _buildBody(StoreData? store) {
    if (_selectedTab == 4) return _buildProfileTab(store);
    if (_selectedTab == 5) return _buildMoreTab();
    if (_loadingStores) {
      return Center(child: CircularProgressIndicator(color: _ink));
    }
    if (_error != null) {
      return _MessageState(
        icon: Icons.cloud_off_outlined,
        title: 'Não foi possível carregar suas lojas',
        message: _error!,
        actionLabel: 'Tentar novamente',
        onAction: _loadStores,
      );
    }
    if (_stores.isEmpty) {
      return _MessageState(
        icon: Icons.storefront_outlined,
        title: 'Nenhuma loja vinculada',
        message:
            'Seu perfil ainda não tem uma loja atribuída. Fale com a equipe '
            'da plataforma para vincular sua loja.',
        actionLabel: 'Atualizar',
        onAction: _loadStores,
      );
    }
    if (_loadingContent) {
      return Center(child: CircularProgressIndicator(color: _ink));
    }
    if (_contentError != null) {
      return _MessageState(
        icon: Icons.cloud_off_outlined,
        title: 'Não foi possível carregar o painel',
        message: _contentError!,
        actionLabel: 'Tentar novamente',
        onAction: () => _loadStoreContent(store!),
      );
    }
    return Column(
      children: [
        if (_stores.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing8,
            ),
            child: DropdownButtonFormField<String>(
              initialValue: store?.id,
              decoration: const InputDecoration(
                labelText: 'Loja',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final item in _stores)
                  DropdownMenuItem(value: item.id, child: Text(item.name)),
              ],
              onChanged: (id) {
                final matches = _stores.where((item) => item.id == id);
                _selectStore(matches.isEmpty ? null : matches.first);
              },
            ),
          ),
        if (_saving) LinearProgressIndicator(color: _ink),
        Expanded(
          child: switch (_selectedTab) {
            0 => _buildHomeTab(store!),
            1 => _buildOrdersTab(store!),
            2 => _buildReportsTab(store!),
            6 => _buildPromotionAnalyticsTab(store!),
            _ => _buildStoreTab(store!),
          },
        ),
      ],
    );
  }

  Widget _metricCard(String title, String value, IconData icon) {
    final width = (MediaQuery.sizeOf(context).width - 44) / 2;
    return SizedBox(
      width: width,
      child: Card(
        elevation: AppAppearance.layoutSize0,
        color: AppAppearance.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
          side: BorderSide(color: _border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: _panelAccent),
              const SizedBox(height: AppAppearance.layoutSize12),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeTitleLarge,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize4),
              Text(title, style: TextStyle(color: _muted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader(
    String title, {
    String? actionLabel,
    VoidCallback? onAction,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeLarge,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
        ),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel)),
      ],
    ),
  );

  Widget _salesBars(List<StoreDailySales> sales) {
    if (sales.isEmpty) {
      return const _EmptyPanel(
        title: 'Sem vendas no período',
        message: 'As vendas aparecerão aqui quando os pedidos forem pagos.',
      );
    }
    final maxRevenue = sales.fold<int>(
      0,
      (maxValue, item) =>
          item.revenueCents > maxValue ? item.revenueCents : maxValue,
    );
    return Column(
      children: [
        for (final item in sales)
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppAppearance.spacing6,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: AppAppearance.layoutSize52,
                  child: Text(
                    item.date.length >= 10 ? item.date.substring(5) : item.date,
                    style: TextStyle(
                      color: _muted,
                      fontSize: AppAppearance.fontSizeCaption,
                    ),
                  ),
                ),
                Expanded(
                  child: LinearProgressIndicator(
                    value: maxRevenue == 0 ? 0 : item.revenueCents / maxRevenue,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusTight,
                    ),
                    color: _panelAccent,
                    backgroundColor: _brandContainer,
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize8),
                SizedBox(
                  width: AppAppearance.layoutSize90,
                  child: Text(
                    _money.format(item.revenueCents / 100),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildReportsTab(StoreData store) {
    final analytics = _analytics;
    return RefreshIndicator(
      color: _panelAccent,
      onRefresh: () => _loadAnalytics(store),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing28,
        ),
        children: [
          const Text(
            'Desempenho da loja',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeHeading,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize4),
          Text(
            'Os indicadores começam a contar a partir da implantação.',
            style: TextStyle(color: _muted),
          ),
          const SizedBox(height: AppAppearance.layoutSize16),
          Wrap(
            spacing: 8,
            children: [
              for (final period in const ['7d', '30d', '90d'])
                ChoiceChip(
                  label: Text(switch (period) {
                    '7d' => '7 dias',
                    '30d' => '30 dias',
                    _ => '90 dias',
                  }),
                  selected: period == _analyticsPeriod,
                  onSelected: (selected) {
                    if (selected) _loadAnalytics(store, period: period);
                  },
                ),
            ],
          ),
          if (_analyticsError != null)
            _MessageState(
              icon: Icons.cloud_off_outlined,
              title: 'Relatórios indisponíveis',
              message: _analyticsError!,
              actionLabel: 'Tentar novamente',
              onAction: () => _loadAnalytics(store),
            )
          else if (_loadingAnalytics && analytics == null)
            Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing24),
              child: Center(
                child: CircularProgressIndicator(color: _panelAccent),
              ),
            )
          else if (analytics != null) ...[
            const SizedBox(height: AppAppearance.layoutSize12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _metricCard('Pedidos', '${analytics.orders}', Icons.receipt),
                _metricCard(
                  'Vendas pagas',
                  '${analytics.paidOrders}',
                  Icons.check_circle_outline,
                ),
                _metricCard(
                  'Faturamento',
                  _money.format(analytics.revenueCents / 100),
                  Icons.payments_outlined,
                ),
                _metricCard(
                  'Ticket médio',
                  _money.format(analytics.averageTicketCents / 100),
                  Icons.shopping_bag_outlined,
                ),
                _metricCard(
                  'Visualizações',
                  '${analytics.views}',
                  Icons.visibility_outlined,
                ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize24),
            _sectionHeader('Vendas por dia'),
            _salesBars(analytics.salesByDay),
            const SizedBox(height: AppAppearance.layoutSize24),
            _sectionHeader('Produtos mais vendidos'),
            if (analytics.topProducts.isEmpty)
              const _EmptyPanel(
                title: 'Sem produtos vendidos',
                message: 'As vendas pagas aparecerão neste relatório.',
              )
            else
              for (final product in analytics.topProducts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(product.name),
                  subtitle: Text('${product.quantity} unidades'),
                  trailing: Text(
                    _money.format(product.revenueCents / 100),
                    style: const TextStyle(
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _sectionHeader('Horários de maior movimento'),
            if (analytics.peakHours.isEmpty)
              const Text('Ainda não há dados suficientes.')
            else
              for (final hour in analytics.peakHours)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule_rounded),
                  title: Text('${hour.hour}:00'),
                  trailing: Text('${hour.orders} pedidos'),
                ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _sectionHeader('Agendamentos no período'),
            for (final entry in analytics.appointmentCounts.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_appointmentStatusLabel(entry.key)),
                trailing: Text('${entry.value}'),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPromotionAnalyticsTab(StoreData store) {
    final analytics = _promotionAnalytics;
    final canShowMetrics =
        analytics != null && _promotionAnalyticsError == null;
    return RefreshIndicator(
      color: _panelAccent,
      onRefresh: () => _loadPromotionAnalytics(store),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing28,
        ),
        itemCount: canShowMetrics ? analytics.promotions.length + 1 : 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Painel de promoções',
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeHeading,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _saving ? null : () => _editPromotion(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Criar'),
                    ),
                  ],
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                Text(
                  'Visualizações e cliques são únicos por cliente e dia. '
                  'Pedidos e vendas consideram apenas pagamentos aprovados. '
                  'Os dados começam a contar após esta atualização.',
                  style: TextStyle(color: _muted),
                ),
                const SizedBox(height: AppAppearance.layoutSize16),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final period in const ['7d', '30d', '90d'])
                      ChoiceChip(
                        label: Text(switch (period) {
                          '7d' => '7 dias',
                          '30d' => '30 dias',
                          _ => '90 dias',
                        }),
                        selected: period == _promotionAnalyticsPeriod,
                        onSelected: (selected) {
                          if (selected) {
                            _loadPromotionAnalytics(store, period: period);
                          }
                        },
                      ),
                  ],
                ),
                if (_saving) LinearProgressIndicator(color: _panelAccent),
                if (_promotionAnalyticsError != null)
                  _MessageState(
                    icon: Icons.cloud_off_outlined,
                    title: 'Métricas indisponíveis',
                    message: _promotionAnalyticsError!,
                    actionLabel: 'Tentar novamente',
                    onAction: () => _loadPromotionAnalytics(store),
                  )
                else if (_loadingPromotionAnalytics && analytics == null)
                  Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing24),
                    child: Center(
                      child: CircularProgressIndicator(color: _panelAccent),
                    ),
                  )
                else if (analytics != null) ...[
                  const SizedBox(height: AppAppearance.layoutSize12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _metricCard(
                        'Visualizações únicas',
                        '${analytics.views}',
                        Icons.visibility_outlined,
                      ),
                      _metricCard(
                        'Cliques únicos',
                        '${analytics.clicks}',
                        Icons.touch_app_outlined,
                      ),
                      _metricCard(
                        'Pedidos com promoção',
                        '${analytics.orders}',
                        Icons.receipt_long_outlined,
                      ),
                      _metricCard(
                        'Itens vendidos',
                        '${analytics.redemptions}',
                        Icons.sell_outlined,
                      ),
                      _metricCard(
                        'Vendas promocionais',
                        _money.format(analytics.revenueCents / 100),
                        Icons.payments_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    'Itens vendidos são unidades pagas com desconto automático; '
                    'esta loja não usa código de cupom neste fluxo.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: _muted),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize20),
                  _sectionHeader('Promoções e resultados'),
                  if (analytics.promotions.isEmpty) ...[
                    const _EmptyPanel(
                      title: 'Nenhuma promoção cadastrada',
                      message:
                          'Crie uma oferta para começar a acompanhar os resultados.',
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    FilledButton.icon(
                      onPressed: _saving ? null : () => _editPromotion(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Criar promoção'),
                    ),
                  ],
                ],
              ],
            );
          }
          final item = analytics!.promotions[index - 1];
          final managedPromotion = _managedPromotion(item.id);
          final status = item.archived
              ? 'Arquivada'
              : !item.active
              ? 'Pausada'
              : item.endsAt?.isBefore(DateTime.now()) == true
              ? 'Encerrada'
              : item.startsAt?.isAfter(DateTime.now()) == true
              ? 'Agendada'
              : 'Ativa';
          final discount = item.discountType == 'PERCENT'
              ? '${item.discountValue}% de desconto'
              : '${_money.format(item.discountValue / 100)} de desconto';
          return Card(
            key: ValueKey('merchant-promotion-${item.id}'),
            margin: const EdgeInsets.only(top: AppAppearance.spacing12),
            color: AppAppearance.background,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
              side: BorderSide(color: _border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.local_offer_outlined, color: _panelAccent),
                      const SizedBox(width: AppAppearance.spacing10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: const TextStyle(
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                            Text(
                              '${item.productName} · $discount',
                              style: TextStyle(color: _muted),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize6),
                            Text(
                              status,
                              style: TextStyle(
                                color: item.active && !item.archived
                                    ? AppAppearance.colorFF2E7D32
                                    : _muted,
                                fontWeight: AppAppearance.fontWeightSemiBold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (managedPromotion != null)
                        PopupMenuButton<String>(
                          tooltip: 'Ações da promoção',
                          onSelected: (value) {
                            switch (value) {
                              case 'edit':
                                _editPromotion(managedPromotion);
                                break;
                              case 'art':
                                _sharePromotionArtwork(store, managedPromotion);
                                break;
                              case 'toggle':
                                _setPromotionActive(
                                  managedPromotion,
                                  !managedPromotion.active,
                                );
                                break;
                              case 'archive':
                                _removePromotion(managedPromotion);
                                break;
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Editar'),
                            ),
                            const PopupMenuItem(
                              value: 'art',
                              child: Text('Editar arte'),
                            ),
                            PopupMenuItem(
                              value: 'toggle',
                              child: Text(
                                managedPromotion.active ? 'Pausar' : 'Ativar',
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'archive',
                              child: Text('Excluir e arquivar'),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _promotionMetricChip(
                        Icons.visibility_outlined,
                        '${item.views} visualizações',
                      ),
                      _promotionMetricChip(
                        Icons.touch_app_outlined,
                        '${item.clicks} cliques',
                      ),
                      _promotionMetricChip(
                        Icons.receipt_long_outlined,
                        '${item.orders} pedidos',
                      ),
                      _promotionMetricChip(
                        Icons.sell_outlined,
                        '${item.redemptions} itens',
                      ),
                      _promotionMetricChip(
                        Icons.payments_outlined,
                        _money.format(item.revenueCents / 100),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _promotionMetricChip(IconData icon, String label) => Chip(
    avatar: Icon(icon, size: AppAppearance.layoutSize18),
    label: Text(label),
    visualDensity: VisualDensity.compact,
  );

  StorePromotion? _managedPromotion(String id) {
    for (final promotion in _promotions) {
      if (promotion.id == id) return promotion;
    }
    return null;
  }

  Widget _buildStoreTab(StoreData store) {
    return RefreshIndicator(
      color: _panelAccent,
      onRefresh: () => _loadStoreContent(store),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing28,
        ),
        children: [
          _StoreHeader(store: store),
          const SizedBox(height: AppAppearance.layoutSize12),
          if (_isAndroidDashboard) ...[
            Text(
              'O que você quer fazer?',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: BrandColors.ink,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing10),
            _merchantActionGrid([
              _merchantActionCard(
                key: const ValueKey('merchant-store-details'),
                icon: Icons.storefront_outlined,
                title: 'Dados e aparência',
                subtitle: 'Atualize informações e apresentação da loja.',
                onTap: _saving ? null : _editStore,
              ),
              _merchantActionCard(
                key: const ValueKey('merchant-store-couriers'),
                icon: Icons.delivery_dining_rounded,
                title: 'Entregadores',
                subtitle: 'Convide e organize quem faz as entregas.',
                onTap: _saving ? null : _manageCouriers,
              ),
              _merchantActionCard(
                key: const ValueKey('merchant-store-add-product'),
                icon: Icons.add_shopping_cart_rounded,
                title: 'Adicionar produto',
                subtitle: 'Cadastre um item para vender na vitrine.',
                onTap: _saving ? null : () => _editProduct(),
              ),
              _merchantActionCard(
                key: const ValueKey('merchant-store-add-promotion'),
                icon: Icons.local_offer_rounded,
                title: 'Criar promoção',
                subtitle: 'Ofereça descontos por produto e período.',
                onTap: _saving ? null : () => _editPromotion(),
              ),
            ]),
          ] else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : _editStore,
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Editar aparência e dados'),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _manageCouriers,
                  icon: const Icon(Icons.delivery_dining_outlined),
                  label: const Text('Entregadores'),
                ),
              ],
            ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _mercadoPagoCard(),
          _mercadoPagoPointCard(),
          const SizedBox(height: AppAppearance.layoutSize12),
          _profileSection(
            'Categorias',
            children: [
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: const Text('Adicionar categoria'),
                onTap: _saving ? null : () => _editCategory(),
              ),
              if (_categories.isEmpty)
                const ListTile(
                  title: Text('Nenhuma categoria cadastrada'),
                  subtitle: Text('Organize os produtos por seção.'),
                ),
              for (final category in _categories)
                ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusSmall,
                    ),
                    child: Container(
                      width: AppAppearance.layoutSize48,
                      height: AppAppearance.layoutSize48,
                      color: _brandContainer,
                      child: category.imageUrl == null
                          ? Icon(Icons.category_outlined, color: _brand)
                          : Image.network(
                              category.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  Icon(Icons.category_outlined, color: _brand),
                            ),
                    ),
                  ),
                  title: Text(category.name),
                  subtitle: Text(
                    '${category.productCount} produtos'
                    '${category.active ? '' : ' · inativa'}',
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Editar categoria',
                    onSelected: (value) {
                      if (value == 'edit') _editCategory(category);
                      if (value == 'disable') _removeCategory(category);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Editar')),
                      if (category.active)
                        const PopupMenuItem(
                          value: 'disable',
                          child: Text('Desativar'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _sectionHeader(
            'Cardápio e produtos',
            actionLabel: 'Adicionar',
            onAction: _saving ? null : () => _editProduct(),
          ),
          if (_products.isEmpty)
            const _EmptyPanel(
              title: 'Seu catálogo está vazio',
              message: 'Cadastre produtos para vender na vitrine.',
            ),
          for (final product in _products)
            _ProductTile(
              product: product,
              money: _money,
              onEdit: () => _editProduct(product),
              onRemove: () => _removeProduct(product),
            ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _profileSection(
            'Promoções automáticas',
            children: [
              ListTile(
                leading: const Icon(Icons.insights_outlined),
                title: const Text('Painel de promoções'),
                subtitle: const Text('Métricas e gerenciamento das ofertas'),
                onTap: () => _openMoreDetail(6),
              ),
              ListTile(
                leading: const Icon(Icons.local_offer_outlined),
                title: const Text('Criar promoção'),
                subtitle: const Text('Desconto por produto e período'),
                onTap: _saving ? null : () => _editPromotion(),
              ),
              if (_promotions.isEmpty)
                const ListTile(
                  title: Text('Nenhuma promoção cadastrada'),
                  subtitle: Text(
                    'O desconto será aplicado pelo servidor durante a validade.',
                  ),
                ),
              for (final promotion in _promotions)
                ListTile(
                  leading: const Icon(Icons.sell_outlined),
                  title: Text(promotion.name),
                  subtitle: Text(
                    '${promotion.productName} · '
                    '${promotion.discountType == 'PERCENT' ? '${promotion.discountValue}%' : _money.format(promotion.discountValue / 100)}'
                    '${promotion.active ? '' : ' · inativa'}',
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Ações da promoção',
                    onSelected: (value) {
                      if (value == 'edit') _editPromotion(promotion);
                      if (value == 'archive') _removePromotion(promotion);
                      if (value == 'art') {
                        _sharePromotionArtwork(store, promotion);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Editar')),
                      const PopupMenuItem(
                        value: 'art',
                        child: Text('Editar arte'),
                      ),
                      const PopupMenuItem(
                        value: 'archive',
                        child: Text('Excluir e arquivar'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _profileSection(
            'Serviços e profissionais',
            children: [
              ListTile(
                leading: const Icon(Icons.add_circle_outline),
                title: const Text('Cadastrar serviço'),
                onTap: _saving ? null : () => _editService(),
              ),
              for (final service in _services)
                ListTile(
                  title: Text(service.name),
                  subtitle: Text(
                    '${_money.format(service.priceCents / 100)} · '
                    '${service.durationMinutes} min'
                    '${service.professional?.name == null ? '' : ' · ${service.professional!.name}'}',
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Ações do serviço',
                    onSelected: (value) {
                      if (value == 'edit') _editService(service);
                      if (value == 'disable') _removeService(service);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'disable', child: Text('Desativar')),
                    ],
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.person_add_alt_1_outlined),
                title: const Text('Cadastrar profissional'),
                onTap: _saving ? null : () => _editProfessional(),
              ),
              for (final professional in _professionals)
                ListTile(
                  title: Text(professional.name),
                  subtitle: Text(professional.role),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Ações do profissional',
                    onSelected: (value) {
                      if (value == 'edit') _editProfessional(professional);
                      if (value == 'disable') {
                        _removeProfessional(professional);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'disable', child: Text('Desativar')),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _profileSection(
            'Agenda e horários',
            children: [
              ListTile(
                leading: const Icon(Icons.event_available_outlined),
                title: const Text('Adicionar horário'),
                subtitle: const Text('Horários só confirmam após aprovação'),
                onTap: _saving ? null : _createAvailability,
              ),
              if (_availability.isEmpty)
                const ListTile(
                  title: Text('Sem horários cadastrados para hoje'),
                ),
              for (final slot in _availability)
                ListTile(
                  leading: Icon(
                    slot.status == 'AVAILABLE'
                        ? Icons.schedule_rounded
                        : Icons.event_busy_outlined,
                  ),
                  title: Text('${slot.startTime} – ${slot.endTime}'),
                  subtitle: Text(
                    '${slot.serviceName ?? 'Atendimento'} · ${slot.status}',
                  ),
                  trailing: slot.status == 'AVAILABLE'
                      ? IconButton(
                          tooltip: 'Remover horário',
                          onPressed: _saving
                              ? null
                              : () => _removeAvailability(slot),
                          icon: const Icon(Icons.delete_outline),
                        )
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTab(StoreData? store) {
    final user = context.watch<AuthProvider>().user;
    final avatar = avatarImageProvider(user?.avatarUrl);
    final deliverySummary = store == null
        ? ''
        : !store.deliveryEnabled
        ? 'Entrega desativada. Configure a taxa para habilitar.'
        : store.deliveryFeeMode == 'FIXED'
        ? 'Taxa de entrega: ${_money.format(store.deliveryFeeCents / 100)}'
        : 'A loja absorve até '
              '${_distanceField(store.deliveryFreeDistanceMeters)} km';

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppAppearance.spacing16,
        AppAppearance.spacing16,
        AppAppearance.spacing16,
        AppAppearance.spacing28,
      ),
      children: [
        Card(
          elevation: AppAppearance.layoutSize0,
          color: _surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
            side: BorderSide(color: _border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Row(
              children: [
                if (_isAndroidDashboard)
                  Material(
                    color: AppAppearance.colorFFEDEDED,
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const ValueKey('merchant-profile-avatar-edit'),
                      customBorder: const CircleBorder(),
                      onTap: _savingProfileAvatar ? null : _editProfileAvatar,
                      child: SizedBox(
                        width: AppAppearance.layoutSize64,
                        height: AppAppearance.layoutSize64,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CircleAvatar(
                              radius: AppAppearance.layoutSize32,
                              backgroundColor: AppAppearance.colorFFEDEDED,
                              backgroundImage: avatar,
                              child: avatar == null
                                  ? Icon(
                                      Icons.person_outline_rounded,
                                      size: AppAppearance.layoutSize32,
                                      color: _muted,
                                    )
                                  : null,
                            ),
                            if (_savingProfileAvatar)
                              const Positioned.fill(
                                child: IgnorePointer(
                                  child: Center(
                                    child: SizedBox(
                                      width: AppAppearance.layoutSize24,
                                      height: AppAppearance.layoutSize24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              right: AppAppearance.spacing0,
                              bottom: AppAppearance.spacing0,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppAppearance.neutralSurface,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppAppearance.paletteWhite,
                                      width: AppAppearance.layoutSize2,
                                    ),
                                  ),
                                  child: SizedBox(
                                    width: AppAppearance.layoutSize24,
                                    height: AppAppearance.layoutSize24,
                                    child: Icon(
                                      Icons.photo_camera_outlined,
                                      size: AppAppearance.layoutSize14,
                                      color: _muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  CircleAvatar(
                    radius: AppAppearance.layoutSize32,
                    backgroundColor: AppAppearance.colorFFEDEDED,
                    backgroundImage: avatar,
                    child: avatar == null
                        ? Icon(
                            Icons.person_outline_rounded,
                            size: AppAppearance.layoutSize32,
                            color: _muted,
                          )
                        : null,
                  ),
                const SizedBox(width: AppAppearance.layoutSize14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name ?? 'Comerciante',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeTitle,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                      if (user?.email?.isNotEmpty == true)
                        Text(
                          user!.email!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _muted),
                        ),
                      if (user?.phone?.isNotEmpty == true)
                        Text(
                          user!.phone!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: _muted),
                        ),
                    ],
                  ),
                ),
                if (_isAndroidDashboard)
                  IconButton(
                    tooltip: 'Editar dados pessoais',
                    onPressed: _editPersonalData,
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppAppearance.layoutSize14),
        _profileSection(
          'Ajuda e suporte',
          children: [
            ListTile(
              leading: const Icon(Icons.support_agent_rounded),
              title: const Text('Falar com o suporte'),
              subtitle: const Text('Envie uma solicitação sobre sua loja'),
              onTap: _openSupport,
            ),
          ],
        ),
        const SizedBox(height: AppAppearance.layoutSize14),
        _profileSection(
          'Acesso e segurança',
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: const Text('Dados pessoais'),
              subtitle: const Text('Nome, telefone e e-mail'),
              onTap: _editPersonalData,
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('Segurança'),
              subtitle: const Text('Alterar senha e acesso à conta'),
              onTap: _changePassword,
            ),
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: const Text('Sair da conta'),
              subtitle: const Text('Encerrar esta sessão'),
              onTap: _logout,
            ),
          ],
        ),
        const SizedBox(height: AppAppearance.layoutSize14),
        if (_loadingStores)
          Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Center(child: CircularProgressIndicator(color: _ink)),
          )
        else if (_error != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: const Text('Não foi possível carregar as lojas'),
              subtitle: Text(_error!),
              trailing: IconButton(
                tooltip: 'Tentar novamente',
                onPressed: _loadStores,
                icon: const Icon(Icons.refresh),
              ),
            ),
          )
        else if (store == null)
          const Card(
            child: ListTile(
              leading: Icon(Icons.storefront_outlined),
              title: Text('Nenhuma loja vinculada'),
              subtitle: Text(
                'Fale com a equipe da plataforma para vincular sua loja.',
              ),
            ),
          )
        else ...[
          if (_stores.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing14),
              child: DropdownButtonFormField<String>(
                initialValue: store.id,
                decoration: const InputDecoration(
                  labelText: 'Loja selecionada',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final item in _stores)
                    DropdownMenuItem(value: item.id, child: Text(item.name)),
                ],
                onChanged: (id) {
                  final matches = _stores.where((item) => item.id == id);
                  _selectStore(matches.isEmpty ? null : matches.first);
                },
              ),
            ),
          _profileSection(
            'Atalhos da loja',
            children: [
              ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(store.name),
                subtitle: Text(
                  store.description?.trim().isNotEmpty == true
                      ? store.description!
                      : 'Dados comerciais e canais de contato',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _editStore,
              ),
              ListTile(
                leading: const Icon(Icons.delivery_dining_outlined),
                title: const Text('Taxas e entrega'),
                subtitle: Text(deliverySummary),
                trailing: const Icon(Icons.chevron_right),
                onTap: _editStore,
              ),
              ListTile(
                leading: const Icon(Icons.restaurant_menu_rounded),
                title: const Text('Editar cardápio'),
                subtitle: const Text('Produtos, preços, estoque e variantes'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _selectTab(0),
              ),
              ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Ver pedidos'),
                subtitle: const Text('Acompanhar e atualizar pedidos'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _selectTab(1),
              ),
              ListTile(
                leading: const Icon(Icons.delivery_dining_outlined),
                title: const Text('Entregadores da loja'),
                subtitle: const Text('Consultar ou convidar entregadores'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _manageCouriers,
              ),
            ],
          ),
          _mercadoPagoCard(),
          _mercadoPagoPointCard(),
        ],
        const SizedBox(height: AppAppearance.layoutSize14),
        _profileSection(
          'Zona de segurança',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing4,
                AppAppearance.spacing16,
                AppAppearance.spacing8,
              ),
              child: Text(
                'A exclusão da conta é permanente e exige a confirmação da senha.',
                style: TextStyle(color: _muted),
              ),
            ),
            const AccountDeletionButton(),
          ],
        ),
      ],
    );
  }

  Widget _profileSection(String title, {required List<Widget> children}) =>
      Card(
        elevation: AppAppearance.layoutSize0,
        color: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          side: BorderSide(color: _border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing16,
                AppAppearance.spacing16,
                AppAppearance.spacing4,
              ),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ),
            ...children,
          ],
        ),
      );

  Widget _mercadoPagoCard() {
    final status = _mercadoPagoStatus;
    final connected = status?.connected ?? false;
    return Card(
      margin: const EdgeInsets.fromLTRB(
        AppAppearance.spacing16,
        AppAppearance.spacing8,
        AppAppearance.spacing16,
        AppAppearance.spacing4,
      ),
      elevation: AppAppearance.layoutSize0,
      color: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        side: BorderSide(color: _border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.account_balance_wallet_outlined),
                const SizedBox(width: AppAppearance.layoutSize8),
                Expanded(
                  child: Text(
                    connected
                        ? 'Mercado Pago — Pix online'
                        : 'Mercado Pago para Pix online',
                    style: const TextStyle(
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
                if (connected)
                  const Icon(
                    Icons.check_circle,
                    color: AppAppearance.colorFF17803D,
                  ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize4),
            Text(
              status?.configured == false
                  ? 'A conexão precisa ser configurada pela plataforma.'
                  : 'Integração Marketplace: gera Pix no checkout. Comissão de R\$ 0,50 por pedido.',
              style: TextStyle(
                color: _muted,
                fontSize: AppAppearance.fontSizeCaption,
              ),
            ),
            if (!connected) ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed:
                      status?.configured == true && !_connectingMercadoPago
                      ? _connectStoreMercadoPago
                      : null,
                  child: Text(
                    _connectingMercadoPago
                        ? 'Abrindo Mercado Pago...'
                        : 'Conectar conta do Pix',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _mercadoPagoPointCard() {
    final status = _mercadoPagoPointStatus;
    final devices = _mercadoPagoPointDevices;
    final connected = status?.connected ?? false;
    final selectedDeviceId = devices?.selectedDeviceId ?? status?.pointDeviceId;
    StoreMercadoPagoPointDevice? selectedDevice;
    if (devices != null && selectedDeviceId != null) {
      for (final device in devices.devices) {
        if (device.id == selectedDeviceId) {
          selectedDevice = device;
          break;
        }
      }
    }
    final selectedDeviceInPdv = selectedDevice?.operatingMode == 'PDV';
    final visibleSelectedDeviceId =
        devices != null &&
            !devices.devices.any((device) => device.id == selectedDeviceId)
        ? null
        : selectedDeviceId;
    return Card(
      margin: const EdgeInsets.fromLTRB(
        AppAppearance.spacing16,
        AppAppearance.spacing4,
        AppAppearance.spacing16,
        AppAppearance.spacing8,
      ),
      elevation: AppAppearance.layoutSize0,
      color: _surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
        side: BorderSide(color: _border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.point_of_sale_outlined),
                const SizedBox(width: AppAppearance.layoutSize8),
                const Expanded(
                  child: Text(
                    'Mercado Pago Point — maquininha da loja',
                    style: TextStyle(fontWeight: AppAppearance.fontWeightBold),
                  ),
                ),
                if (connected)
                  const Icon(
                    Icons.check_circle,
                    color: AppAppearance.colorFF17803D,
                  ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize4),
            Text(
              status?.configured == false
                  ? 'A conexão Point precisa ser configurada pela plataforma.'
                  : connected
                  ? status?.pointReady == true
                        ? devices == null
                              ? 'Conta conectada. Verificando o modo da maquininha $selectedDeviceId...'
                              : selectedDevice == null
                              ? 'A maquininha selecionada não foi encontrada na conta conectada. Atualize a lista de terminais.'
                              : selectedDeviceInPdv
                              ? 'Conta conectada. Maquininha $selectedDeviceId pronta em modo PDV. Comissão de R\$ 0,50 nos pedidos de entrega.'
                              : 'Maquininha $selectedDeviceId em modo ${selectedDevice.operatingMode ?? 'não identificado'}. Ative o modo PDV para receber cobranças do app.'
                        : 'Conta da loja conectada. Selecione a maquininha para aceitar cartão na entrega. Comissão: R\$ 0,50 por pagamento.'
                  : 'Integração separada do Pix online: conecta a conta e a maquininha Point pertencentes à loja.',
              style: TextStyle(
                color: _muted,
                fontSize: AppAppearance.fontSizeCaption,
              ),
            ),
            if (!connected) ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed:
                      status?.configured == true && !_connectingMercadoPagoPoint
                      ? _connectStoreMercadoPagoPoint
                      : null,
                  child: Text(
                    _connectingMercadoPagoPoint
                        ? 'Abrindo Mercado Pago...'
                        : 'Conectar conta Point da loja',
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              Wrap(
                spacing: AppAppearance.layoutSize8,
                runSpacing: AppAppearance.layoutSize8,
                children: [
                  OutlinedButton(
                    onPressed: _refreshStoreMercadoPagoPointStatus,
                    child: const Text('Atualizar status'),
                  ),
                  OutlinedButton(
                    onPressed: _loadingMercadoPagoPointDevices
                        ? null
                        : _loadStoreMercadoPagoPointDevices,
                    child: Text(
                      _loadingMercadoPagoPointDevices
                          ? 'Carregando maquininhas...'
                          : 'Carregar maquininhas',
                    ),
                  ),
                ],
              ),
              if (devices != null && devices.devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppAppearance.spacing8),
                  child: Text(
                    'Nenhuma maquininha Point foi encontrada na conta da loja.',
                    style: TextStyle(color: _muted),
                  ),
                ),
              if (devices != null && devices.devices.isNotEmpty) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Maquininha da loja',
                    border: OutlineInputBorder(),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: visibleSelectedDeviceId,
                      items: [
                        for (final device in devices.devices)
                          DropdownMenuItem(
                            value: device.id,
                            child: Text(
                              device.externalPosId?.isNotEmpty == true
                                  ? '${device.externalPosId} (${device.id}) · ${device.operatingMode ?? 'modo desconhecido'}'
                                  : '${device.id} · ${device.operatingMode ?? 'modo desconhecido'}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _savingMercadoPagoPointDevice
                          ? null
                          : _selectStoreMercadoPagoPointDevice,
                    ),
                  ),
                ),
                if (_savingMercadoPagoPointDevice)
                  const Padding(
                    padding: EdgeInsets.only(top: AppAppearance.spacing8),
                    child: LinearProgressIndicator(),
                  ),
              ],
              if (status?.pointReady == true &&
                  selectedDevice != null &&
                  !selectedDeviceInPdv) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _activatingStoreMercadoPagoPointDevice
                        ? null
                        : _activateStoreMercadoPagoPointDevice,
                    icon: _activatingStoreMercadoPagoPointDevice
                        ? const SizedBox(
                            width: AppAppearance.layoutSize18,
                            height: AppAppearance.layoutSize18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.settings_input_antenna),
                    label: Text(
                      _activatingStoreMercadoPagoPointDevice
                          ? 'Ativando modo PDV...'
                          : 'Ativar modo PDV',
                    ),
                  ),
                ),
              ],
            ],
            if (connected && _store != null)
              _storePointTestChargeSection(
                _store!.id,
                canSendTestCharge:
                    status?.pointReady == true && selectedDeviceInPdv,
                operatingMode: selectedDevice?.operatingMode,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrdersTab(StoreData store) {
    final activeOrders = _orders.where(_isActiveOrder).toList(growable: false);
    final completedOrders = _orders
        .where((order) => order.status == 'COMPLETED')
        .toList(growable: false);
    final cancelledOrders = _orders
        .where((order) => order.status == 'CANCELLED')
        .toList(growable: false);
    final orderRows = <_OrderListRow>[];

    void addOrderSection(
      String title,
      List<StoreOrderSummary> orders,
      String emptyMessage,
    ) {
      orderRows.add(_OrderListRow.header(title));
      if (orders.isEmpty) {
        orderRows.add(_OrderListRow.empty(emptyMessage));
      } else {
        for (final order in orders) {
          orderRows.add(_OrderListRow.order(order));
        }
      }
    }

    addOrderSection(
      'Pedidos em andamento',
      activeOrders,
      'Não há pedidos em andamento.',
    );
    addOrderSection(
      'Finalizados',
      completedOrders,
      'Os pedidos concluídos aparecerão aqui.',
    );
    addOrderSection(
      'Cancelados',
      cancelledOrders,
      'Não há pedidos cancelados.',
    );
    final appointmentCount = _appointments.isEmpty ? 1 : _appointments.length;
    return RefreshIndicator(
      color: _panelAccent,
      onRefresh: () => _loadStoreContent(store),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing12,
          AppAppearance.spacing16,
          AppAppearance.spacing24,
        ),
        itemCount: 1 + appointmentCount + orderRows.length,
        itemBuilder: (context, index) {
          if (index == 0) return _sectionHeader('Agendamentos');
          if (index <= appointmentCount) {
            if (_appointments.isEmpty) {
              return const _EmptyPanel(
                title: 'Nenhum agendamento',
                message: 'As solicitações de horário aparecerão aqui.',
              );
            }
            return _merchantAppointmentTile(_appointments[index - 1]);
          }

          final row = orderRows[index - appointmentCount - 1];
          return switch (row.type) {
            _OrderListRowType.header => _sectionHeader(row.title!),
            _OrderListRowType.empty => _EmptyPanel(
              title: row.title!,
              message: row.message!,
            ),
            _OrderListRowType.order => _buildOrderTile(row.order!),
          };
        },
      ),
    );
  }

  Widget _buildOrderTile(StoreOrderSummary order) => _OrderTile(
    order: order,
    money: _money,
    onAdvance: _saving ? null : () => _advanceOrderStatus(order),
    onCancel: _saving ? null : () => _cancelOrder(order),
    onConfirmPayment: _saving ? null : () => _confirmOrderPayment(order),
    onDispatch: _saving ? null : () => _dispatchOrder(order),
    onSettleCourierFreight: _saving ? null : () => _settleCourierFreight(order),
    onViewPickupPin: () => _showPickupPin(order),
  );

  Widget _merchantAppointmentTile(StoreAppointment appointment) {
    final pending = appointment.status == 'PENDING';
    final date = appointment.date == null
        ? 'Data indisponível'
        : DateFormat('dd/MM/yyyy').format(appointment.date!);
    return Card(
      elevation: AppAppearance.layoutSize0,
      margin: const EdgeInsets.only(bottom: AppAppearance.spacing10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        side: const BorderSide(color: AppAppearance.colorFFE8E1ED),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              appointment.serviceName,
              style: const TextStyle(
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize4),
            Text(
              '${appointment.customerName ?? 'Cliente'} · $date às ${appointment.startTime}',
              style: TextStyle(color: _muted),
            ),
            if (appointment.professionalName != null)
              Text(
                'Profissional: ${appointment.professionalName}',
                style: TextStyle(color: _muted),
              ),
            if (appointment.customerNote?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing6),
                child: Text('Observação: ${appointment.customerNote}'),
              ),
            if (!pending) ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              Text(
                _appointmentStatusLabel(appointment.status),
                style: TextStyle(
                  color: _panelAccent,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
            if (pending) ...[
              const SizedBox(height: AppAppearance.layoutSize10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => _reviewAppointment(appointment, 'REJECTED'),
                      child: const Text('Recusar'),
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize8),
                  Expanded(
                    child: FilledButton(
                      style: AppAppearance.filledButtonStyle(
                        backgroundColor: _panelAccent,
                      ),
                      onPressed: _saving
                          ? null
                          : () => _reviewAppointment(appointment, 'CONFIRMED'),
                      child: const Text('Aprovar'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _reviewAppointment(
    StoreAppointment appointment,
    String status,
  ) async {
    final store = _store;
    if (store == null || _saving) return;
    final noteController = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          status == 'CONFIRMED' ? 'Aprovar horário?' : 'Recusar horário?',
        ),
        content: TextField(
          controller: noteController,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Mensagem para o cliente (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, noteController.text),
            child: Text(status == 'CONFIRMED' ? 'Confirmar' : 'Recusar'),
          ),
        ],
      ),
    );
    noteController.dispose();
    if (note == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.updateManagedAppointment(
        store.id,
        appointment.id,
        status: status,
        merchantNote: note,
      );
      await _loadStoreContent(store);
      if (mounted) _showMessage('Solicitação atualizada.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _StoreHeader extends StatelessWidget {
  const _StoreHeader({required this.store});

  final StoreData store;

  @override
  Widget build(BuildContext context) {
    final brand = _storeBrandColor(store.brandColor);
    final logo = store.logoImage;
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        border: Border.all(color: AppAppearance.colorFFE8E1ED),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
            child: Container(
              width: AppAppearance.layoutSize56,
              height: AppAppearance.layoutSize56,
              color: brand.withValues(alpha: 0.1),
              child: logo == null
                  ? Icon(
                      Icons.storefront_outlined,
                      size: AppAppearance.layoutSize28,
                      color: brand,
                    )
                  : Image.network(
                      logo,
                      fit: BoxFit.cover,
                      cacheWidth: 168,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.storefront_outlined,
                        size: AppAppearance.layoutSize28,
                        color: brand,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeLarge,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize3),
                Text(
                  store.status == 'active'
                      ? 'Loja ativa'
                      : 'Status: ${store.status}',
                  style: const TextStyle(
                    color: AppAppearance.storefrontMuted,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.money,
    required this.onEdit,
    required this.onRemove,
  });

  final StoreProduct product;
  final NumberFormat money;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Card(
    color: AppAppearance.paletteWhite,
    elevation: AppAppearance.layoutSize0,
    margin: const EdgeInsets.only(bottom: AppAppearance.spacing10),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      side: const BorderSide(color: AppAppearance.storefrontBorder),
    ),
    child: ListTile(
      minTileHeight: 76,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing14,
        vertical: AppAppearance.spacing6,
      ),
      leading: Container(
        width: AppAppearance.layoutSize48,
        height: AppAppearance.layoutSize48,
        decoration: BoxDecoration(
          color: AppAppearance.storefrontSubtle,
          borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
        ),
        child: const Icon(
          Icons.inventory_2_outlined,
          color: AppAppearance.colorFF444444,
        ),
      ),
      title: Text(
        product.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: AppAppearance.spacing4),
        child: Text(
          '${money.format(product.priceCents / 100)}'
          '${product.trackInventory ? '  ·  estoque ${product.stockQuantity}' : ''}'
          '${product.active ? '' : '  ·  inativo'}',
          style: const TextStyle(color: AppAppearance.storefrontMuted),
        ),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Ações do produto',
        onSelected: (value) => value == 'edit' ? onEdit() : onRemove(),
        itemBuilder: (context) => const [
          PopupMenuItem(value: 'edit', child: Text('Editar')),
          PopupMenuItem(value: 'remove', child: Text('Desativar')),
        ],
      ),
      onTap: onEdit,
    ),
  );
}

enum _OrderListRowType { header, empty, order }

class _OrderListRow {
  const _OrderListRow.header(this.title)
    : type = _OrderListRowType.header,
      order = null,
      message = null;

  const _OrderListRow.empty(this.message)
    : type = _OrderListRowType.empty,
      title = 'Nenhum pedido',
      order = null;

  const _OrderListRow.order(this.order)
    : type = _OrderListRowType.order,
      title = null,
      message = null;

  final _OrderListRowType type;
  final String? title;
  final String? message;
  final StoreOrderSummary? order;
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({
    required this.order,
    required this.money,
    required this.onAdvance,
    required this.onCancel,
    required this.onConfirmPayment,
    required this.onDispatch,
    required this.onSettleCourierFreight,
    required this.onViewPickupPin,
  });

  final StoreOrderSummary order;
  final NumberFormat money;
  final VoidCallback? onAdvance;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirmPayment;
  final VoidCallback? onDispatch;
  final VoidCallback? onSettleCourierFreight;
  final VoidCallback? onViewPickupPin;

  @override
  Widget build(BuildContext context) {
    final nextStatus = _nextOrderStage(order);
    final canCancel = _canCancelOrder(order);
    final needsPaymentConfirmation =
        order.status == 'COMPLETED' &&
        order.paymentStatus == 'UNPAID' &&
        const [
          'CASH_ON_DELIVERY',
          'CARD_ON_DELIVERY',
          'CASH_AT_PICKUP',
          'CARD_AT_PICKUP',
        ].contains(order.paymentMethod);
    final canDispatch =
        order.deliveryMethod == 'DELIVERY' &&
        order.status == 'READY_FOR_PICKUP';
    final needsCourierSettlement =
        order.deliveryMethod == 'DELIVERY' &&
        order.status == 'COMPLETED' &&
        order.courierFeeCents != null &&
        order.courierSettlementStatus != 'PAID';
    return Card(
      color: AppAppearance.paletteWhite,
      elevation: AppAppearance.layoutSize0,
      margin: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        side: const BorderSide(color: AppAppearance.storefrontBorder),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: _orderStatusColor(order.status),
              width: AppAppearance.layoutSize6,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pedido ${order.id.substring(0, order.id.length.clamp(0, 8).toInt())}',
                      style: const TextStyle(
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                  _StatusBadge(status: order.status),
                ],
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              Text(
                order.customerName ?? 'Cliente',
                style: const TextStyle(color: AppAppearance.colorFF444444),
              ),
              const SizedBox(height: AppAppearance.layoutSize4),
              Text(
                '${_paymentMethodLabel(order.paymentMethod)} · '
                '${_paymentStatusLabel(order.paymentStatus)}',
                style: const TextStyle(color: AppAppearance.storefrontMuted),
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              for (final item in order.items)
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: AppAppearance.spacing4,
                  ),
                  child: Text(
                    '${item.quantity} × ${item.productName}'
                    '${item.variantName == null ? '' : ' (${item.variantName})'}',
                    style: const TextStyle(
                      color: AppAppearance.storefrontMuted,
                    ),
                  ),
                ),
              const Divider(height: AppAppearance.layoutSize20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.deliveryMethod == 'DELIVERY'
                          ? 'Entrega'
                          : 'Retirada',
                      style: const TextStyle(
                        color: AppAppearance.storefrontMuted,
                      ),
                    ),
                  ),
                  Text(
                    money.format(order.totalCents / 100),
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeBodyLarge,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ],
              ),
              if (order.deliveryAddress != null) ...[
                const SizedBox(height: AppAppearance.layoutSize6),
                Text(
                  order.deliveryAddress!,
                  style: const TextStyle(color: AppAppearance.storefrontMuted),
                ),
              ],
              if (nextStatus != null) ...[
                const SizedBox(height: AppAppearance.layoutSize12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Próxima etapa',
                            style: TextStyle(
                              color: AppAppearance.storefrontMuted,
                              fontSize: AppAppearance.fontSizeCaption,
                            ),
                          ),
                          const SizedBox(height: AppAppearance.layoutSize3),
                          Text(
                            'Segure 3s para ${_statusLabel(nextStatus)}',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                  fontWeight: AppAppearance.fontWeightBold,
                                ),
                          ),
                        ],
                      ),
                    ),
                    _HoldToAdvanceButton(
                      nextStatus: nextStatus,
                      color: _orderStatusColor(nextStatus),
                      onComplete: onAdvance,
                    ),
                  ],
                ),
              ],
              if (order.status == 'PENDING' &&
                  order.paymentMethod == 'PIX' &&
                  order.paymentStatus != 'PAID') ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                const Text(
                  'Aguarde a confirmação do Pix para aceitar o pedido.',
                  style: TextStyle(
                    color: AppAppearance.colorFFB96800,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
              if (canCancel) ...[
                const SizedBox(height: AppAppearance.layoutSize4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: onCancel,
                    style: AppAppearance.textButtonStyle(
                      foregroundColor: AppAppearance.paletteRed,
                    ),
                    icon: const Icon(
                      Icons.cancel_outlined,
                      size: AppAppearance.layoutSize18,
                    ),
                    label: const Text('Cancelar pedido'),
                  ),
                ),
              ],
              if (needsPaymentConfirmation) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: onConfirmPayment,
                    child: const Text('Confirmar pagamento recebido'),
                  ),
                ),
              ],
              if (canDispatch) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onDispatch,
                    icon: const Icon(Icons.delivery_dining),
                    label: const Text('Despachar para entregador da loja'),
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: onViewPickupPin,
                    child: const Text(
                      'Ver PIN de retirada aceito pelo entregador',
                    ),
                  ),
                ),
              ],
              if (order.courierFeeCents != null) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                Text(
                  'Frete do entregador: ${money.format(order.courierFeeCents! / 100)}'
                  '${order.courierSettlementStatus == 'PAID' ? ' · acerto confirmado (${order.courierSettlementMethod == 'PIX' ? 'Pix' : 'dinheiro'})' : ''}',
                ),
              ],
              if (needsCourierSettlement) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: onSettleCourierFreight,
                    child: const Text('Confirmar acerto do frete'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HoldToAdvanceButton extends StatefulWidget {
  const _HoldToAdvanceButton({
    required this.nextStatus,
    required this.color,
    required this.onComplete,
  });

  final String nextStatus;
  final Color color;
  final VoidCallback? onComplete;

  @override
  State<_HoldToAdvanceButton> createState() => _HoldToAdvanceButtonState();
}

class _HoldToAdvanceButtonState extends State<_HoldToAdvanceButton>
    with TickerProviderStateMixin {
  static const _holdDuration = Duration(milliseconds: 2500);

  late final AnimationController _holdProgress;
  late final AnimationController _pulse;
  Timer? _holdTimer;
  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _holdProgress = AnimationController(vsync: this, duration: _holdDuration);
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void didUpdateWidget(covariant _HoldToAdvanceButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onComplete == null && _holding) _cancelHold();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _holdProgress.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _startHold() {
    if (_holding || widget.onComplete == null) return;
    setState(() => _holding = true);
    _pulse.repeat(reverse: true);
    _holdProgress.forward(from: 0);
    _holdTimer = Timer(_holdDuration, _completeHold);
  }

  void _cancelHold() {
    if (!_holding) return;
    _holdTimer?.cancel();
    _holdTimer = null;
    setState(() => _holding = false);
    _holdProgress
      ..stop()
      ..value = 0;
    _pulse
      ..stop()
      ..value = 0;
  }

  void _completeHold() {
    if (!_holding) return;
    _holdTimer = null;
    setState(() => _holding = false);
    _pulse
      ..stop()
      ..value = 0;
    _holdProgress.value = 0;
    widget.onComplete?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onComplete != null;
    final label = 'Segure 3 segundos para ${_statusLabel(widget.nextStatus)}';
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onLongPress: enabled ? _startHold : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: enabled ? (_) => _startHold() : null,
        onLongPressEnd: enabled ? (_) => _cancelHold() : null,
        onLongPressCancel: enabled ? _cancelHold : null,
        child: SizedBox(
          width: AppAppearance.layoutSize64,
          height: AppAppearance.layoutSize64,
          child: Center(
            child: AnimatedBuilder(
              animation: Listenable.merge([_holdProgress, _pulse]),
              builder: (context, child) {
                final scale = _holding ? 1 + (_pulse.value * 0.1) : 1.0;
                return Transform.scale(
                  scale: scale,
                  child: SizedBox(
                    width: AppAppearance.layoutSize54,
                    height: AppAppearance.layoutSize54,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: _holding ? _holdProgress.value : 0,
                          color: widget.color,
                          backgroundColor: widget.color.withValues(alpha: 0.16),
                          strokeWidth: AppAppearance.layoutSize3,
                        ),
                        Container(
                          width: AppAppearance.layoutSize44,
                          height: AppAppearance.layoutSize44,
                          decoration: BoxDecoration(
                            color: widget.color.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _holding
                                ? Icons.more_horiz_rounded
                                : Icons.touch_app_rounded,
                            color: enabled
                                ? widget.color
                                : AppAppearance.colorFF9A929F,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = _orderStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing10,
        vertical: AppAppearance.spacing6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
      ),
      child: Text(
        _statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: AppAppearance.fontSizeCaption,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      vertical: AppAppearance.spacing30,
      horizontal: AppAppearance.spacing18,
    ),
    child: Column(
      children: [
        const Icon(
          Icons.inbox_outlined,
          size: AppAppearance.layoutSize36,
          color: AppAppearance.storefrontMuted,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeLarge,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        const SizedBox(height: AppAppearance.layoutSize6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppAppearance.storefrontMuted),
        ),
      ],
    ),
  );
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppAppearance.layoutSize42,
            color: AppAppearance.storefrontMuted,
          ),
          const SizedBox(height: AppAppearance.layoutSize14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeTitleLarge,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppAppearance.storefrontMuted),
          ),
          const SizedBox(height: AppAppearance.layoutSize16),
          FilledButton(
            onPressed: onAction,
            style: AppAppearance.filledButtonStyle(
              backgroundColor: AppAppearance.ink,
              foregroundColor: AppAppearance.paletteWhite,
              minimumSize: const Size(
                AppAppearance.layoutSize160,
                AppAppearance.layoutSize48,
              ),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    ),
  );
}

class _ProductEditorSheet extends StatefulWidget {
  const _ProductEditorSheet({this.product, required this.categories});

  final StoreProduct? product;
  final List<StoreCategory> categories;

  @override
  State<_ProductEditorSheet> createState() => _ProductEditorSheetState();
}

class _ProductEditorSheetState extends State<_ProductEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _imageUrl;
  late final TextEditingController _stock;
  final List<_VariantDraft> _variants = [];
  bool _trackInventory = false;
  bool _active = true;
  String? _categoryId;

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _name = TextEditingController(text: product?.name ?? '');
    _description = TextEditingController(text: product?.description ?? '');
    _price = TextEditingController(
      text: product == null ? '' : _moneyField(product.priceCents),
    );
    _imageUrl = TextEditingController(text: product?.imageUrl ?? '');
    _stock = TextEditingController(text: '${product?.stockQuantity ?? 0}');
    _trackInventory = product?.trackInventory ?? false;
    _active = product?.active ?? true;
    _categoryId = product?.categoryId;
    for (final variant
        in product?.variants.where((item) => item.active) ??
            const <StoreProductVariant>[]) {
      _variants.add(_VariantDraft.fromVariant(variant));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _price.dispose();
    _imageUrl.dispose();
    _stock.dispose();
    for (final variant in _variants) {
      variant.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, <String, Object?>{
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'priceCents': _parseMoney(_price.text),
      'imageUrl': _imageUrl.text.trim().isEmpty ? null : _imageUrl.text.trim(),
      'categoryId': _categoryId,
      'trackInventory': _trackInventory,
      'stockQuantity': _trackInventory ? int.parse(_stock.text.trim()) : 0,
      'active': _active,
      'variants': [for (final variant in _variants) variant.toJson()],
    });
  }

  void _addVariant() {
    setState(() => _variants.add(_VariantDraft()));
  }

  void _removeVariant(int index) {
    setState(() {
      _variants.removeAt(index).dispose();
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: AppAppearance.spacing20,
      right: AppAppearance.spacing20,
      top: AppAppearance.spacing16,
      bottom: MediaQuery.viewInsetsOf(context).bottom + AppAppearance.spacing20,
    ),
    child: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.product == null ? 'Novo produto' : 'Editar produto',
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeDisplaySmall,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize16),
            _field(_name, 'Nome do produto', required: true),
            _field(_description, 'Descrição', maxLines: 3),
            _field(
              _price,
              'Preço (R\$)',
              required: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (value) => _parseMoneyOrNull(value ?? '') == null
                  ? 'Informe um preço válido.'
                  : null,
            ),
            _field(
              _imageUrl,
              'URL da imagem (opcional)',
              keyboardType: TextInputType.url,
            ),
            DropdownButtonFormField<String?>(
              initialValue: _categoryId,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Sem categoria'),
                ),
                for (final category in widget.categories.where(
                  (item) => item.active,
                ))
                  DropdownMenuItem<String?>(
                    value: category.id,
                    child: Text(category.name),
                  ),
              ],
              onChanged: (value) => setState(() => _categoryId = value),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Variantes',
                    style: TextStyle(fontWeight: AppAppearance.fontWeightBold),
                  ),
                ),
                TextButton.icon(
                  onPressed: _addVariant,
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar'),
                ),
              ],
            ),
            for (var index = 0; index < _variants.length; index++)
              _VariantFields(
                key: ValueKey(_variants[index]),
                variant: _variants[index],
                onRemove: () => _removeVariant(index),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Controlar estoque'),
              value: _trackInventory,
              onChanged: (value) => setState(() => _trackInventory = value),
            ),
            if (_trackInventory)
              _field(
                _stock,
                'Quantidade em estoque',
                required: true,
                keyboardType: TextInputType.number,
                validator: (value) => _parseStock(value ?? '') == null
                    ? 'Informe uma quantidade entre 0 e 1.000.000.'
                    : null,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Produto ativo na vitrine'),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _submit,
                style: AppAppearance.filledButtonStyle(
                  backgroundColor: _merchantDashboardAccent(context),
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size.fromHeight(
                    AppAppearance.layoutSize52,
                  ),
                ),
                child: const Text('Salvar produto'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
    child: TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator:
          validator ??
          (required
              ? (value) => value == null || value.trim().isEmpty
                    ? 'Campo obrigatório.'
                    : null
              : null),
    ),
  );
}

class _VariantDraft {
  _VariantDraft({
    this.id,
    String name = '',
    String sku = '',
    String price = '',
    String stock = '0',
  }) : name = TextEditingController(text: name),
       sku = TextEditingController(text: sku),
       price = TextEditingController(text: price),
       stock = TextEditingController(text: stock);

  factory _VariantDraft.fromVariant(StoreProductVariant variant) =>
      _VariantDraft(
        id: variant.id,
        name: variant.name,
        sku: variant.sku ?? '',
        price: variant.priceCents == null
            ? ''
            : _moneyField(variant.priceCents!),
        stock: '${variant.stockQuantity}',
      );

  final String? id;
  final TextEditingController name;
  final TextEditingController sku;
  final TextEditingController price;
  final TextEditingController stock;

  Map<String, Object?> toJson() => {
    if (id != null) 'id': id,
    'name': name.text.trim(),
    'sku': sku.text.trim().isEmpty ? null : sku.text.trim(),
    'priceCents': price.text.trim().isEmpty ? null : _parseMoney(price.text),
    'stockQuantity': int.parse(stock.text.trim()),
  };

  void dispose() {
    name.dispose();
    sku.dispose();
    price.dispose();
    stock.dispose();
  }
}

class _VariantFields extends StatelessWidget {
  const _VariantFields({
    super.key,
    required this.variant,
    required this.onRemove,
  });

  final _VariantDraft variant;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: AppAppearance.spacing12),
    padding: const EdgeInsets.all(AppAppearance.spacing12),
    decoration: BoxDecoration(
      color: AppAppearance.storefrontSubtle,
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
    ),
    child: Column(
      children: [
        TextFormField(
          controller: variant.name,
          decoration: const InputDecoration(
            labelText: 'Nome da variante (ex.: tamanho ou cor)',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Informe o nome da variante.'
              : null,
        ),
        TextFormField(
          controller: variant.sku,
          decoration: const InputDecoration(labelText: 'SKU (opcional)'),
        ),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: variant.price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Preço (opcional)',
                ),
                validator: (value) =>
                    value == null ||
                        value.trim().isEmpty ||
                        _parseMoneyOrNull(value) != null
                    ? null
                    : 'Preço inválido.',
              ),
            ),
            const SizedBox(width: AppAppearance.layoutSize12),
            Expanded(
              child: TextFormField(
                controller: variant.stock,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Estoque'),
                validator: (value) => _parseStock(value ?? '') == null
                    ? 'Estoque inválido.'
                    : null,
              ),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remover variante'),
          ),
        ),
      ],
    ),
  );
}

class _StoreEditorSheet extends StatefulWidget {
  const _StoreEditorSheet({required this.store});

  final StoreData store;

  @override
  State<_StoreEditorSheet> createState() => _StoreEditorSheetState();
}

class _StoreEditorSheetState extends State<_StoreEditorSheet> {
  static const _brandColorOptions = <String, String>{
    '#111111': 'Preto',
    '#6426d6': 'Roxo',
    '#1565c0': 'Azul',
    '#ed2b5a': 'Vermelho',
    '#2e7d32': 'Verde',
  };

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _whatsapp;
  late final TextEditingController _fee;
  late final TextEditingController _freeDistance;
  late final TextEditingController _website;
  late final TextEditingController _logoImage;
  late final TextEditingController _heroImage;
  late bool _deliveryEnabled;
  late bool _bookingEnabled;
  late String _brandColor;
  late String _deliveryFeeMode;

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    _name = TextEditingController(text: store.name);
    _description = TextEditingController(text: store.description ?? '');
    _whatsapp = TextEditingController(text: store.whatsapp ?? '');
    _fee = TextEditingController(text: _moneyField(store.deliveryFeeCents));
    _freeDistance = TextEditingController(
      text: _distanceField(store.deliveryFreeDistanceMeters),
    );
    _website = TextEditingController(text: store.website ?? '');
    _logoImage = TextEditingController(text: store.logoImage ?? '');
    _heroImage = TextEditingController(text: store.heroImage ?? '');
    _deliveryEnabled = store.deliveryEnabled;
    _bookingEnabled = store.bookingEnabled;
    final normalizedBrandColor = store.brandColor.toLowerCase();
    _brandColor = RegExp(r'^#[0-9a-f]{6}$').hasMatch(normalizedBrandColor)
        ? normalizedBrandColor
        : '#6426d6';
    _deliveryFeeMode = store.deliveryFeeMode;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _whatsapp.dispose();
    _fee.dispose();
    _freeDistance.dispose();
    _website.dispose();
    _logoImage.dispose();
    _heroImage.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, <String, Object?>{
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'whatsapp': _whatsapp.text.trim(),
      'bookingEnabled': _bookingEnabled,
      'brandColor': _brandColor,
      'logoImage': _logoImage.text.trim(),
      'heroImage': _heroImage.text.trim(),
      'deliveryEnabled': _deliveryEnabled,
      'deliveryFeeMode': _deliveryEnabled ? _deliveryFeeMode : 'FIXED',
      'deliveryFeeCents': _deliveryEnabled && _deliveryFeeMode == 'FIXED'
          ? _parseMoney(_fee.text)
          : 0,
      'deliveryFreeDistanceMeters':
          _deliveryEnabled && _deliveryFeeMode == 'ABSORB_UP_TO_DISTANCE'
          ? _parseDistance(_freeDistance.text)
          : 0,
      'website': _website.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: AppAppearance.spacing20,
      right: AppAppearance.spacing20,
      top: AppAppearance.spacing16,
      bottom: MediaQuery.viewInsetsOf(context).bottom + AppAppearance.spacing20,
    ),
    child: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Configurações da loja',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeDisplaySmall,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize16),
            _settingField(_name, 'Nome', required: true),
            _settingField(_description, 'Descrição', maxLines: 3),
            _settingField(_whatsapp, 'WhatsApp'),
            DropdownButtonFormField<String>(
              initialValue: _brandColor,
              decoration: const InputDecoration(
                labelText: 'Cor principal da vitrine',
                border: OutlineInputBorder(),
              ),
              items: [
                if (!_brandColorOptions.containsKey(_brandColor))
                  DropdownMenuItem(
                    value: _brandColor,
                    child: const Text('Cor atual'),
                  ),
                for (final option in _brandColorOptions.entries)
                  DropdownMenuItem(
                    value: option.key,
                    child: Text(option.value),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _brandColor = value);
              },
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _settingField(_logoImage, 'Logo da loja (URL HTTPS, opcional)'),
            _settingField(_heroImage, 'Imagem de capa (URL HTTPS, opcional)'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aceita solicitações de agendamento'),
              value: _bookingEnabled,
              onChanged: (value) => setState(() => _bookingEnabled = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Oferece entrega'),
              value: _deliveryEnabled,
              onChanged: (value) => setState(() => _deliveryEnabled = value),
            ),
            if (_deliveryEnabled && _deliveryFeeMode == 'FIXED')
              const Padding(
                padding: EdgeInsets.only(bottom: AppAppearance.spacing12),
                child: Text(
                  'Informe uma taxa maior que R\$ 0,00 para habilitar a entrega.',
                ),
              ),
            if (_deliveryEnabled) ...[
              DropdownButtonFormField<String>(
                initialValue: _deliveryFeeMode,
                decoration: const InputDecoration(
                  labelText: 'Política da taxa de entrega',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'FIXED',
                    child: Text('Cobrar taxa definida pela loja'),
                  ),
                  DropdownMenuItem(
                    value: 'ABSORB_UP_TO_DISTANCE',
                    child: Text('Absorver até uma distância'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _deliveryFeeMode = value);
                  }
                },
              ),
              const SizedBox(height: AppAppearance.layoutSize12),
            ],
            if (_deliveryEnabled && _deliveryFeeMode == 'FIXED')
              _settingField(
                _fee,
                'Taxa de entrega paga pelo cliente (R\$)',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  final cents = _parseMoneyOrNull(value ?? '');
                  if (cents == null) return 'Informe uma taxa válida.';
                  if (cents <= 0) {
                    return 'Informe uma taxa maior que R\$ 0,00.';
                  }
                  return null;
                },
              ),
            if (_deliveryEnabled &&
                _deliveryFeeMode == 'ABSORB_UP_TO_DISTANCE') ...[
              _settingField(
                _freeDistance,
                'Distância que a loja absorve (km)',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) => _parseDistanceOrNull(value ?? '') == null
                    ? 'Informe uma distância entre 0 e 100 km.'
                    : null,
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: AppAppearance.spacing12),
                child: Text(
                  'Acima dessa distância, o cliente paga somente os '
                  'quilômetros excedentes, pela tarifa e pelo limite definidos '
                  'pela plataforma.',
                ),
              ),
            ],
            _settingField(_website, 'Site (URL HTTPS)'),
            const SizedBox(height: AppAppearance.layoutSize12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _submit,
                style: AppAppearance.filledButtonStyle(
                  backgroundColor: _merchantDashboardAccent(context),
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size.fromHeight(
                    AppAppearance.layoutSize52,
                  ),
                ),
                child: const Text('Salvar configurações'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _settingField(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
    child: TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator:
          validator ??
          (required
              ? (value) => value == null || value.trim().isEmpty
                    ? 'Campo obrigatório.'
                    : null
              : null),
    ),
  );
}

Color _merchantDashboardAccent(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.android
    ? BrandColors.primary
    : AppAppearance.primary;

String? _imageContentTypeFor(XFile file) {
  final mimeType = file.mimeType?.toLowerCase();
  if (mimeType != null && mimeType.isNotEmpty) return mimeType;
  final extension = file.path.toLowerCase().split('.').last;
  return switch (extension) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => null,
  };
}

Color _storeBrandColor(String value) {
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    return AppAppearance.primary;
  }
  final rgb = int.tryParse(value.substring(1), radix: 16);
  return rgb == null ? AppAppearance.primary : Color(0xFF000000 | rgb);
}

const Map<String, List<String>> _nextStatuses = {
  'PENDING': ['ACCEPTED', 'CANCELLED'],
  'ACCEPTED': ['PREPARING', 'CANCELLED'],
  'PREPARING': ['READY_FOR_PICKUP', 'OUT_FOR_DELIVERY', 'CANCELLED'],
  'READY_FOR_PICKUP': ['COMPLETED', 'CANCELLED'],
  'OUT_FOR_DELIVERY': ['COMPLETED'],
};

bool _isActiveOrder(StoreOrderSummary order) => const {
  'PENDING',
  'ACCEPTED',
  'PREPARING',
  'READY_FOR_PICKUP',
  'OUT_FOR_DELIVERY',
  'CANCELLATION_PENDING',
}.contains(order.status);

String? _nextOrderStage(StoreOrderSummary order) {
  for (final status in _nextStatuses[order.status] ?? const <String>[]) {
    if (status == 'CANCELLED') continue;
    if (order.deliveryMethod == 'DELIVERY' &&
        const ['OUT_FOR_DELIVERY', 'COMPLETED'].contains(status)) {
      continue;
    }
    if (order.deliveryMethod != 'DELIVERY' && status == 'OUT_FOR_DELIVERY') {
      continue;
    }
    if (status == 'ACCEPTED' &&
        order.paymentMethod == 'PIX' &&
        order.paymentStatus != 'PAID') {
      continue;
    }
    return status;
  }
  return null;
}

bool _canCancelOrder(StoreOrderSummary order) =>
    (_nextStatuses[order.status]?.contains('CANCELLED') ?? false) &&
    order.paymentStatus != 'PAID';

Color _orderStatusColor(String status) => switch (status) {
  'PENDING' => AppAppearance.colorFFB96800,
  'ACCEPTED' => AppAppearance.freshBuyerMarket,
  'PREPARING' => AppAppearance.colorFFB45309,
  'READY_FOR_PICKUP' => AppAppearance.colorFF16834F,
  'OUT_FOR_DELIVERY' => AppAppearance.colorFF7E22CE,
  'CANCELLATION_PENDING' => AppAppearance.colorFFB96800,
  'COMPLETED' => AppAppearance.colorFF6B7280,
  'CANCELLED' => AppAppearance.colorFFDC2626,
  _ => AppAppearance.colorFF71677A,
};

String _statusLabel(String status) => switch (status) {
  'PENDING' => 'Pendente',
  'ACCEPTED' => 'Aceito',
  'PREPARING' => 'Em preparo',
  'READY_FOR_PICKUP' => 'Pronto para retirada',
  'OUT_FOR_DELIVERY' => 'Saiu para entrega',
  'CANCELLATION_PENDING' => 'Cancelamento solicitado',
  'COMPLETED' => 'Concluído',
  'CANCELLED' => 'Cancelado',
  _ => status,
};

String _appointmentStatusLabel(String status) => switch (status) {
  'PENDING' => 'Aguardando aprovação',
  'CONFIRMED' => 'Confirmado',
  'REJECTED' => 'Recusado',
  'CANCELLED' => 'Cancelado',
  'COMPLETED' => 'Concluído',
  _ => status,
};

String _paymentMethodLabel(String method) => switch (method) {
  'PIX' => 'Pix',
  'CASH_ON_DELIVERY' => 'Dinheiro na entrega',
  'CARD_ON_DELIVERY' => 'Cartão na entrega',
  'CASH_AT_PICKUP' => 'Dinheiro na retirada',
  'CARD_AT_PICKUP' => 'Cartão na retirada',
  _ => 'Combinar com a loja',
};

String _paymentStatusLabel(String status) => switch (status) {
  'UNPAID' => 'A pagar',
  'PENDING' => 'Aguardando pagamento',
  'PAID' => 'Pago',
  'FAILED' => 'Falhou',
  'REFUNDED' => 'Reembolsado',
  'DISPUTED' => 'Em contestação',
  _ => status,
};

String _moneyField(int cents) {
  final value = (cents / 100).toStringAsFixed(2);
  return value.replaceAll('.', ',');
}

String _distanceField(int meters) {
  final kilometers = meters / 1000;
  return kilometers == kilometers.roundToDouble()
      ? kilometers.toStringAsFixed(0)
      : kilometers.toStringAsFixed(2);
}

int? _parseDistanceOrNull(String value) {
  final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
  if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 100) {
    return null;
  }
  return (parsed * 1000).round();
}

int _parseDistance(String value) => _parseDistanceOrNull(value)!;

int? _parseMoneyOrNull(String value) {
  final text = value.trim().replaceAll('R\$', '').replaceAll(' ', '');
  if (text.isEmpty) return null;
  final normalized = text.contains(',')
      ? text.replaceAll('.', '').replaceAll(',', '.')
      : text;
  final amount = double.tryParse(normalized);
  if (amount == null || !amount.isFinite || amount < 0 || amount > 1000000) {
    return null;
  }
  return (amount * 100).round();
}

int _parseMoney(String value) => _parseMoneyOrNull(value)!;

int? _parseStock(String value) {
  final quantity = int.tryParse(value.trim());
  if (quantity == null || quantity < 0 || quantity > 1000000) return null;
  return quantity;
}

class _StoreOwnerPersonalDataDialog extends StatefulWidget {
  const _StoreOwnerPersonalDataDialog({required this.user});

  final User user;

  @override
  State<_StoreOwnerPersonalDataDialog> createState() =>
      _StoreOwnerPersonalDataDialogState();
}

class _StoreOwnerPersonalDataDialogState
    extends State<_StoreOwnerPersonalDataDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.user.name);
    _phone = TextEditingController(text: widget.user.phone ?? '');
    _email = TextEditingController(text: widget.user.email ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, <String, String>{
      'name': _name.text.trim(),
      'phone': _phone.text.trim(),
      'email': _email.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Dados pessoais'),
    content: Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nome'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Informe seu nome.'
                  : null,
            ),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telefone'),
            ),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-mail'),
              validator: (value) {
                final email = value?.trim() ?? '';
                if (email.isNotEmpty &&
                    (!email.contains('@') || !email.contains('.'))) {
                  return 'Informe um e-mail válido.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
  );
}

class _StoreOwnerPasswordDialog extends StatefulWidget {
  const _StoreOwnerPasswordDialog();

  @override
  State<_StoreOwnerPasswordDialog> createState() =>
      _StoreOwnerPasswordDialogState();
}

class _StoreOwnerPasswordDialogState extends State<_StoreOwnerPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();

  @override
  void dispose() {
    _currentPassword.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, <String, String>{
      'currentPassword': _currentPassword.text,
      'newPassword': _newPassword.text,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Alterar senha'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _currentPassword,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Senha atual'),
            validator: (value) => value == null || value.isEmpty
                ? 'Informe sua senha atual.'
                : null,
          ),
          TextFormField(
            controller: _newPassword,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Nova senha (mínimo 8 caracteres)',
            ),
            validator: (value) => value == null || value.length < 8
                ? 'Use pelo menos 8 caracteres.'
                : null,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _save, child: const Text('Alterar')),
    ],
  );
}

class _StoreOwnerLogoutPage extends StatelessWidget {
  const _StoreOwnerLogoutPage();

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: AppAppearance.surface,
        title: const Text('Sair da conta'),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => Navigator.of(context).pop(false),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.logout_rounded,
                    size: AppAppearance.layoutSize48,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: AppAppearance.spacing20),
                  Text(
                    'Deseja sair da sua conta?',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  const Text(
                    'Sua sessão será encerrada neste dispositivo.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppAppearance.spacing24),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: AppAppearance.filledButtonStyle(
                      backgroundColor: AppAppearance.error,
                      foregroundColor: AppAppearance.paletteWhite,
                    ),
                    child: const Text('Sair da conta'),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Continuar na conta'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CategoryLocalImage {
  const _CategoryLocalImage({required this.bytes, required this.contentType});

  final Uint8List bytes;
  final String contentType;
}

class _StoreCategoryEditResult {
  const _StoreCategoryEditResult({required this.values, this.image});

  final Map<String, Object?> values;
  final _CategoryLocalImage? image;
}

class _StoreCategoryEditorPage extends StatefulWidget {
  const _StoreCategoryEditorPage({
    required this.category,
    required this.initialOrder,
    required this.storeType,
  });

  final StoreCategory? category;
  final int initialOrder;
  final String storeType;

  @override
  State<_StoreCategoryEditorPage> createState() =>
      _StoreCategoryEditorPageState();
}

class _StoreCategoryEditorPageState extends State<_StoreCategoryEditorPage> {
  static const _legacyBrand = AppAppearance.colorFF4A08A8;
  static const _legacyInk = AppAppearance.colorFF241533;
  static const _legacyMuted = AppAppearance.colorFF71677A;
  static const _legacyBorder = AppAppearance.colorFFE9E2F0;
  static const _legacyCanvas = AppAppearance.colorFFFAF8FC;
  static const _legacyBrandContainer = AppAppearance.colorFFF3EDF8;
  static const _foodSearchSuggestions = [
    'Pizza',
    'Hambúrguer',
    'Refrigerante',
    'Suco',
    'Bolo',
    'Sorvete',
    'Comida',
  ];

  bool get _isAndroidDashboard =>
      Theme.of(context).platform == TargetPlatform.android;
  Color get _brand => _isAndroidDashboard ? BrandColors.primary : _legacyBrand;
  Color get _ink => _isAndroidDashboard ? BrandColors.ink : _legacyInk;
  Color get _muted => _isAndroidDashboard ? BrandColors.muted : _legacyMuted;
  Color get _border =>
      _isAndroidDashboard ? BrandColors.inputBorder : _legacyBorder;
  Color get _canvas =>
      _isAndroidDashboard ? BrandColors.background : _legacyCanvas;
  Color get _brandContainer => _isAndroidDashboard
      ? BrandColors.primary.withValues(alpha: 0.1)
      : _legacyBrandContainer;

  final _picker = ImagePicker();
  final _imageSearch = TextEditingController();
  late final TextEditingController _name;
  late final TextEditingController _order;
  List<DishIllustrationImage> _images = const [];
  DishIllustrationImage? _selectedIllustration;
  Uint8List? _localImageBytes;
  String? _localImageContentType;
  String? _existingImageUrl;
  bool _searching = false;
  bool _hasSearched = false;
  bool _pickingImage = false;
  bool _imageChanged = false;
  bool _removeImage = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category?.name ?? '');
    _order = TextEditingController(
      text: '${widget.category?.order ?? widget.initialOrder}',
    );
    _imageSearch.text = widget.category?.name ?? '';
    _existingImageUrl = widget.category?.imageUrl;
  }

  @override
  void dispose() {
    _name.dispose();
    _order.dispose();
    _imageSearch.dispose();
    super.dispose();
  }

  Future<void> _searchCategoryImages() async {
    final query = _imageSearch.text.trim();
    if (query.length < 2) {
      setState(() => _searchError = 'Digite pelo menos 2 letras para buscar.');
      return;
    }
    setState(() {
      _searching = true;
      _hasSearched = true;
      _searchError = null;
      _images = const [];
    });
    try {
      final images = await DishIllustrationService.instance.search(
        name: query,
        category: widget.storeType,
      );
      if (!mounted) return;
      setState(() => _images = images);
      if (images.isEmpty) {
        setState(
          () => _searchError =
              'Nenhuma imagem com licença reutilizável foi encontrada. '
              'Tente outra busca.',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _searchError = 'Falha ao buscar imagens: $error');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _pickLocalImage(ImageSource source) async {
    if (_pickingImage) return;
    setState(() => _pickingImage = true);
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 82,
        maxWidth: 1280,
        maxHeight: 1280,
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      final contentType = _contentTypeFor(file);
      if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('A imagem deve ter até 5 MB.');
      }
      if (!const {
        'image/jpeg',
        'image/png',
        'image/webp',
      }.contains(contentType)) {
        throw const FormatException('Use uma imagem JPG, PNG ou WEBP.');
      }
      setState(() {
        _localImageBytes = bytes;
        _localImageContentType = contentType;
        _selectedIllustration = null;
        _existingImageUrl = null;
        _imageChanged = true;
        _removeImage = false;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('FormatException: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  String? _contentTypeFor(XFile file) {
    return _imageContentTypeFor(file);
  }

  void _searchSuggestedFood(String query) {
    _imageSearch.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _searchCategoryImages();
  }

  void _selectIllustration(DishIllustrationImage image) {
    setState(() {
      _selectedIllustration = image;
      _localImageBytes = null;
      _localImageContentType = null;
      _existingImageUrl = null;
      _imageChanged = true;
      _removeImage = false;
    });
  }

  void _clearImage() {
    setState(() {
      _selectedIllustration = null;
      _localImageBytes = null;
      _localImageContentType = null;
      _existingImageUrl = null;
      _imageChanged = true;
      _removeImage = true;
    });
  }

  void _save() {
    final name = _name.text.trim();
    final order = int.tryParse(_order.text.trim());
    if (name.isEmpty || name.length > 80 || order == null || order < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Confira o nome e a posição da categoria.'),
        ),
      );
      return;
    }
    final values = <String, Object?>{
      'name': name,
      'order': order,
      'active': widget.category?.active ?? true,
    };
    if (_imageChanged && _removeImage) {
      values.addAll({
        'imageUrl': null,
        'imageCredit': null,
        'imageLicense': null,
        'imageLicenseUrl': null,
        'imageSourceUrl': null,
      });
    } else {
      final illustration = _selectedIllustration;
      if (illustration != null) {
        values.addAll({
          'imageUrl': illustration.imageUrl,
          'imageCredit': illustration.artist,
          'imageLicense': illustration.license,
          'imageLicenseUrl': illustration.licenseUrl,
          'imageSourceUrl': illustration.sourceUrl,
        });
      }
    }
    final imageBytes = _localImageBytes;
    final imageType = _localImageContentType;
    Navigator.of(context).pop(
      _StoreCategoryEditResult(
        values: values,
        image: imageBytes == null || imageType == null
            ? null
            : _CategoryLocalImage(bytes: imageBytes, contentType: imageType),
      ),
    );
  }

  Widget _selectedImagePreview() {
    final illustration = _selectedIllustration;
    final localBytes = _localImageBytes;
    final existingUrl = _existingImageUrl;
    if (illustration == null && localBytes == null && existingUrl == null) {
      return Container(
        height: AppAppearance.layoutSize148,
        decoration: BoxDecoration(
          color: _brandContainer,
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          border: Border.all(color: _border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.image_outlined,
                color: _muted,
                size: AppAppearance.layoutSize36,
              ),
              SizedBox(height: AppAppearance.layoutSize8),
              Text('Escolha uma imagem para a categoria'),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      child: SizedBox(
        height: AppAppearance.layoutSize180,
        width: double.infinity,
        child: localBytes != null
            ? Image.memory(localBytes, fit: BoxFit.cover)
            : Image.network(
                illustration?.imageUrl ?? existingUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: _brandContainer,
                  child: Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: AppAppearance.layoutSize36,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _imageSourceButtons() => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: _pickingImage
              ? null
              : () => _pickLocalImage(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Galeria'),
          style: AppAppearance.outlinedButtonStyle(
            minimumSize: const Size.fromHeight(AppAppearance.layoutSize48),
            foregroundColor: _brand,
          ),
        ),
      ),
      const SizedBox(width: AppAppearance.layoutSize10),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: _pickingImage
              ? null
              : () => _pickLocalImage(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Câmera'),
          style: AppAppearance.outlinedButtonStyle(
            minimumSize: const Size.fromHeight(AppAppearance.layoutSize48),
            foregroundColor: _brand,
          ),
        ),
      ),
    ],
  );

  Widget _imageSearchResults() {
    if (_searching) {
      return Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing24),
        child: Center(child: CircularProgressIndicator(color: _brand)),
      );
    }
    if (_searchError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing14),
        child: Text(
          _searchError!,
          style: TextStyle(color: _muted),
          textAlign: TextAlign.center,
        ),
      );
    }
    if (_images.isEmpty) {
      if (!_hasSearched) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing14),
        child: Text(
          _searchError ?? 'Nenhuma imagem encontrada. Tente outra busca.',
          style: TextStyle(color: _muted),
          textAlign: TextAlign.center,
        ),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _images.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.9,
      ),
      itemBuilder: (context, index) {
        final image = _images[index];
        final selected = _selectedIllustration?.imageUrl == image.imageUrl;
        return Semantics(
          button: true,
          selected: selected,
          label: 'Selecionar ${image.title}, licença ${image.license}',
          child: InkWell(
            onTap: () => _selectIllustration(image),
            borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
            child: Container(
              decoration: BoxDecoration(
                color: AppAppearance.paletteWhite,
                borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
                border: Border.all(
                  color: selected ? _brand : _border,
                  width: selected ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Image.network(
                      image.imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing8),
                    child: Text(
                      '${image.title}\n${image.license}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        color: _ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _canvas,
    appBar: AppBar(
      backgroundColor: AppAppearance.surface,
      foregroundColor: _ink,
      title: Text(
        widget.category == null ? 'Nova categoria' : 'Editar categoria',
        style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
      ),
      leading: IconButton(
        tooltip: 'Fechar',
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_back),
      ),
    ),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing24,
        ),
        children: [
          TextField(
            controller: _name,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nome da categoria',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: AppAppearance.paletteWhite,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize10),
          TextField(
            controller: _order,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Posição',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: AppAppearance.paletteWhite,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize22),
          Text(
            'Imagem da categoria',
            style: TextStyle(
              color: _ink,
              fontSize: AppAppearance.fontSizeTitle,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize10),
          _selectedImagePreview(),
          if (_selectedIllustration != null) ...[
            const SizedBox(height: AppAppearance.layoutSize8),
            Text(
              'Crédito: ${_selectedIllustration!.artist} · '
              '${_selectedIllustration!.license}',
              style: TextStyle(
                color: _muted,
                fontSize: AppAppearance.fontSizeCaption,
              ),
            ),
          ],
          if (_pickingImage) ...[
            const SizedBox(height: AppAppearance.layoutSize10),
            LinearProgressIndicator(color: _brand),
          ],
          const SizedBox(height: AppAppearance.layoutSize12),
          _imageSourceButtons(),
          if (_selectedIllustration != null ||
              _localImageBytes != null ||
              _existingImageUrl != null) ...[
            const SizedBox(height: AppAppearance.layoutSize4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _clearImage,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remover imagem'),
              ),
            ),
          ],
          const SizedBox(height: AppAppearance.layoutSize14),
          const Divider(),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            'Banco de imagens',
            style: TextStyle(
              color: _ink,
              fontSize: AppAppearance.fontSizeBodyLarge,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize4),
          Text(
            'Busque no Wikimedia Commons. Mostramos imagens com licença '
            'reutilizável e os dados de autoria.',
            style: TextStyle(
              color: _muted,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final suggestion in _foodSearchSuggestions)
                OutlinedButton(
                  onPressed: _searching
                      ? null
                      : () => _searchSuggestedFood(suggestion),
                  style: AppAppearance.outlinedButtonStyle(
                    foregroundColor: _brand,
                    minimumSize: const Size(
                      AppAppearance.layoutSize0,
                      AppAppearance.layoutSize48,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppAppearance.spacing12,
                    ),
                  ),
                  child: Text(suggestion),
                ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _imageSearch,
                  maxLength: 120,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _searchCategoryImages(),
                  decoration: const InputDecoration(
                    labelText: 'Buscar alimento ou bebida',
                    counterText: '',
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: AppAppearance.paletteWhite,
                  ),
                ),
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              SizedBox(
                height: AppAppearance.layoutSize56,
                width: AppAppearance.layoutSize56,
                child: IconButton.filled(
                  tooltip: 'Buscar no banco de imagens',
                  onPressed: _searching ? null : _searchCategoryImages,
                  icon: const Icon(Icons.search),
                ),
              ),
            ],
          ),
          _imageSearchResults(),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing10,
          AppAppearance.spacing16,
          AppAppearance.spacing12,
        ),
        child: SizedBox(
          height: AppAppearance.layoutSize52,
          child: FilledButton(
            onPressed: _pickingImage ? null : _save,
            style: AppAppearance.filledButtonStyle(
              backgroundColor: _brand,
              foregroundColor: AppAppearance.paletteWhite,
              textStyle: const TextStyle(
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            child: const Text('Salvar categoria'),
          ),
        ),
      ),
    ),
  );
}
