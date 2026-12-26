import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../models/store.dart';
import '../../models/store_link_request.dart';
import '../../models/user_model.dart';
import '../../modules/media/in_app_camera_page.dart';
import '../../modules/media/media_selection_service.dart';
import '../../modules/media/profile_photo_editor.dart';
import '../../modules/payment_wallet/payment_wallet_panel.dart';
import '../../modules/payment_wallet/payment_wallet_service.dart';
import '../../providers/auth_provider.dart';
import '../../services/dish_illustration_service.dart';
import '../../services/last_visited_route_service.dart';
import '../../services/store_service.dart';
import '../../services/support_service.dart';
import '../../utils/avatar_image.dart';
import '../../utils/food_store_policy.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/store_category_images.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/app_ui/app_page_content.dart';
import '../../widgets/app_ui/app_date_time_picker.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/app_ui/point_tender_selection_page.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/fresh_buyer_storefront_widgets.dart'
    show FreshBuyerProductCard;
import '../../widgets/logout_confirmation_dialog.dart';
import '../../widgets/promotion_artwork.dart';
import '../../widgets/store_category_photo.dart';
import '../../widgets/merchant_onboarding_sheet.dart';
import '../../widgets/optimized_network_image.dart';
import '../../widgets/pharmacy_prescription_review_page.dart';
import '../../widgets/store_service_request_page.dart';
import '../../widgets/store_order_chat_screen.dart';
import '../../widgets/place_group_config.dart' show PlaceCatalogItem;

enum _OrderViewMode { expedition, boards }

class ProviderStoreDashboardScreen extends StatefulWidget {
  const ProviderStoreDashboardScreen({
    super.key,
    this.service,
    this.paymentWalletService,
    this.preferredStoreId,
    this.skipStartupRouteRestore = false,
  });

  final StoreService? service;
  final PaymentWalletService? paymentWalletService;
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
  static const _orderBoardLaneMaxWidth = 340.0;

  late final StoreService _service;
  late final bool _ownsService;
  late final PaymentWalletService _paymentWalletService;
  late final bool _ownsPaymentWalletService;
  final _merchantMediaPicker = MediaSelectionService();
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
  StoreLinkRequest? _storeLinkRequest;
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
  bool _hasAppliedInitialSection = false;
  bool _userSelectedSection = false;
  bool _savingProfileAvatar = false;
  bool _saving = false;
  int _selectedTab = 0;
  _OrderViewMode _orderViewMode = _OrderViewMode.expedition;
  String _orderExpeditionFilterValue = 'ALL';
  String _menuSearchQuery = '';
  String? _menuSelectedCategoryId;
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
  String? _storePointChargeTender;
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
      _isAndroidDashboard ? BrandColors.surface : AppAppearance.background;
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
    _ownsPaymentWalletService = widget.paymentWalletService == null;
    _paymentWalletService =
        widget.paymentWalletService ??
        PaymentWalletService(
          tokenProvider: _service.tokenProvider ?? () => null,
        );
    _loadStores();
  }

  @override
  void dispose() {
    _storePointChargeTimer?.cancel();
    _promotionNameController.dispose();
    _promotionValueController.dispose();
    if (_ownsPaymentWalletService) _paymentWalletService.dispose();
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
      final linkRequest = stores.isEmpty
          ? await _service.getManagedStoreLinkRequest()
          : null;
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _storeLinkRequest = linkRequest;
        final selectedStoreId = _store?.id ?? widget.preferredStoreId;
        _store = stores.isEmpty
            ? null
            : stores.firstWhere(
                (store) => store.id == selectedStoreId,
                orElse: () => stores.first,
              );
        if (_store != null && !_hasAppliedInitialSection) {
          if (!_userSelectedSection) {
            _selectedTab = _isRestaurantStore(_store!) ? 1 : 0;
          }
          _hasAppliedInitialSection = true;
        }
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

  Future<void> _requestStoreLink() async {
    final result = await showMerchantOnboardingSheet(
      context,
      service: _service,
    );
    if (!mounted || result == null) return;
    setState(() => _storeLinkRequest = result);
    _showMessage('Solicitação enviada. Aguarde a análise da equipe.');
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
    final result = await showDialog<_ProductEditorResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog.fullscreen(
        child: _ProductEditorSheet(product: product, categories: _categories),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final values = result.values;
      final variantValues =
          (values.remove('variants') as List<Map<String, Object?>>?) ??
          const <Map<String, Object?>>[];
      final savedProduct = await _service.saveManagedProduct(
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
      try {
        final mediaIds = <String>[];
        for (final media in result.mediaOrder) {
          final savedMedia = media.savedMedia;
          if (savedMedia != null) {
            mediaIds.add(savedMedia.id);
            continue;
          }
          final pendingMedia = media.pendingMedia!;
          final uploaded = await _service.uploadManagedProductMedia(
            store.id,
            savedProduct.id,
            mediaType: pendingMedia.mediaType,
            contentType: pendingMedia.contentType,
            sizeBytes: pendingMedia.sizeBytes,
            openRead: pendingMedia.file.openRead,
          );
          mediaIds.add(uploaded.id);
        }
        await _service.saveManagedProductMediaOrder(
          store.id,
          savedProduct.id,
          mediaIds: mediaIds,
        );
      } catch (error) {
        await _loadStoreContent(store);
        if (mounted) {
          _showMessage(
            'Produto salvo, mas não foi possível aplicar todas as mídias. '
            '${_errorMessage(error)}',
          );
        }
        return;
      }
      await _loadStoreContent(store);
      if (mounted) _showMessage('Produto salvo.');
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setProductActive(StoreProduct product, bool active) async {
    final store = _store;
    if (store == null || _saving) return;
    setState(() => _saving = true);
    try {
      await _service.saveManagedProduct(
        store.id,
        productId: product.id,
        values: {'active': active},
      );
      await _loadStoreContent(store);
      if (mounted) {
        _showMessage(active ? 'Produto reativado.' : 'Produto pausado.');
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _archiveProduct(StoreProduct product) async {
    final store = _store;
    if (store == null || _saving) return;
    final confirm = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Arquivar produto?'),
        content: Text(
          '${product.name} sairá do catálogo e do painel. '
          'Os pedidos antigos serão preservados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Arquivar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedProduct(store.id, product.id);
      await _loadStoreContent(store);
      if (mounted) _showMessage('Produto arquivado.');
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

  Future<MediaSource?> _chooseMerchantImageSource() =>
      showAppFullScreenBottomSheet<MediaSource>(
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
                      Navigator.of(sheetContext).pop(MediaSource.camera),
                ),
              ),
              Material(
                color: AppAppearance.paletteWhite,
                child: ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Escolher da galeria'),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(MediaSource.gallery),
                ),
              ),
            ],
          ),
        ),
      );

  Future<XFile?> _pickMerchantImage({
    required MediaSource source,
    required int imageQuality,
    required double maxWidth,
    required double maxHeight,
  }) => source == MediaSource.camera
      ? InAppCameraPage.capture(
          context,
          allowedModes: const {CameraCaptureMode.photo},
          imageQuality: imageQuality,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
        )
      : _merchantMediaPicker.pickImage(
          imageQuality: imageQuality,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
        );

  Future<void> _updateStoreLogo() async {
    final store = _store;
    if (store == null || _saving) return;
    final source = await _chooseMerchantImageSource();
    if (source == null || !mounted) return;
    try {
      final file = await _pickMerchantImage(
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
    try {
      final avatarUrl = await selectProfileAvatar(
        context,
        hasCurrentPhoto:
            avatarImageProvider(authProvider.user?.avatarUrl) != null,
      );
      if (avatarUrl == null || !mounted) return;

      setState(() => _savingProfileAvatar = true);
      await authProvider.saveUserAvatar(avatarUrl);
      if (mounted) {
        _showMessage(
          avatarUrl.isEmpty
              ? 'Foto do perfil removida.'
              : 'Foto do perfil atualizada.',
        );
      }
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

  void _openStoreOrderChat(StoreOrderSummary order) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StoreOrderChatScreen(
            service: _service,
            orderId: order.id,
            channel: 'store',
            title: 'Conversa com cliente',
          ),
        ),
      ),
    );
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

  Future<void> _decideOrderCancellation(
    StoreOrderSummary order, {
    required bool approve,
  }) async {
    final store = _store;
    if (store == null || _saving || !order.cancellationApprovalRequired) return;
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: approve ? 'Aceitar cancelamento?' : 'Recusar cancelamento?',
      message: approve
          ? 'O pedido será cancelado. Se já foi retirado, o entregador será avisado para combinar a devolução com a loja.'
          : 'O pedido continuará na etapa atual e o cliente será avisado.',
      confirmLabel: approve ? 'Aceitar cancelamento' : 'Recusar solicitação',
      isDestructive: approve,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await _service.decideManagedOrderCancellation(
        store.id,
        order.id,
        approve: approve,
      );
      await _loadStoreContent(store);
      if (mounted) {
        _showMessage(
          approve ? 'Cancelamento aceito.' : 'Solicitação recusada.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final confirmed = await showAppFullscreenModal<bool>(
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
      final shouldInvite = await showAppFullscreenModal<bool>(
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
      await showAppFullscreenModal<void>(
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
      await showAppFullscreenModal<void>(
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

    final selectedTender =
        _storePointChargeTender ??
        await showPointTenderSelectionPage(context: context);
    if (selectedTender == null || !mounted) return;

    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Enviar teste para a maquininha?',
      message:
          'Esta é uma cobrança real de R\$ 1,00. '
          '${switch (selectedTender) {
            'PIX' => 'O cliente pagará pelo QR Code da maquininha.',
            'DEBIT' => 'O cartão de débito do cliente será debitado.',
            'CREDIT' => 'O cartão de crédito do cliente será cobrado.',
            _ => 'Confirme a forma de pagamento com o cliente.',
          }} '
          'O valor será creditado na conta Mercado Pago da loja. '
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
      _storePointChargeTender = null;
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
      _storePointChargeTender ??= selectedTender;
      final charge = await _service.createManagedStorePointCharge(
        store.id,
        amountCents: _pointTestAmountCents,
        description: _pointTestDescription,
        pointTender: _storePointChargeTender!,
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
      _storePointChargeTender = null;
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
      PerfMonitor.countEvent('timer.payment.store_point_charge_tick');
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

  Future<bool> _editCategory(
    StoreCategory? category, {
    bool refreshContent = true,
    List<StoreCategory>? categories,
  }) async {
    final store = _store;
    if (store == null || _saving) return false;
    final editableCategories = categories ?? _categories;
    final pageTheme = _dashboardTheme(Theme.of(context));
    final result = await Navigator.of(context).push<_StoreCategoryEditResult>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: pageTheme,
          child: _StoreCategoryEditorPage(
            category: category,
            categories: editableCategories,
            storeType: store.type,
          ),
        ),
      ),
    );
    if (result == null || !mounted) return false;
    setState(() => _saving = true);
    var categorySaved = false;
    String? postSaveAction;
    try {
      final savedCategory = await _service.saveManagedCategory(
        store.id,
        categoryId: category?.id,
        values: result.values,
      );
      categorySaved = true;
      final orderedCategoryIds = result.orderedCategoryIds;
      if (orderedCategoryIds != null) {
        postSaveAction = 'reordenar categorias';
        await _service.reorderManagedCategories(
          store.id,
          orderedCategoryIds
              .map((id) => id ?? savedCategory.id)
              .toList(growable: false),
        );
      }
      final image = result.image;
      if (image != null) {
        postSaveAction = 'enviar a imagem';
        await _service.uploadManagedCategoryImage(
          store.id,
          savedCategory.id,
          bytes: image.bytes,
          contentType: image.contentType,
        );
      } else if (result.commonsImagePageId != null) {
        postSaveAction = 'salvar a imagem escolhida';
        await _service.importManagedCategoryCommonsImage(
          store.id,
          savedCategory.id,
          pageId: result.commonsImagePageId!,
        );
      }
      if (mounted) _showMessage('Categoria salva.');
    } catch (error) {
      if (mounted) {
        _showMessage(
          categorySaved && postSaveAction != null
              ? 'Categoria salva, mas não foi possível $postSaveAction: '
                    '${_errorMessage(error)}'
              : _errorMessage(error),
        );
      }
    } finally {
      if (categorySaved && refreshContent && mounted) {
        await _loadStoreContent(store);
      }
      if (mounted) setState(() => _saving = false);
    }
    return categorySaved;
  }

  Future<void> _manageCategories() async {
    final store = _store;
    if (store == null || _saving) return;
    final pageTheme = _dashboardTheme(Theme.of(context));
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: pageTheme,
          child: _StoreCategoryManagementPage(
            categories: _categories,
            products: _products,
            storeType: store.categoryName ?? store.type,
            loadCategories: () => _service.getManagedCategories(store.id),
            editCategory: (category, categories) => _editCategory(
              category,
              refreshContent: false,
              categories: categories,
            ),
            toggleCategoryActive: _toggleManagedCategoryActive,
            deleteCategory: _deleteManagedCategory,
            reorderCategories: (categoryIds) =>
                _service.reorderManagedCategories(store.id, categoryIds),
            errorMessage: _errorMessage,
          ),
        ),
      ),
    );
    if (mounted) await _loadStoreContent(store);
  }

  Future<bool> _toggleManagedCategoryActive(StoreCategory category) async {
    final store = _store;
    if (store == null || _saving) return false;
    setState(() => _saving = true);
    try {
      await _service.saveManagedCategory(
        store.id,
        categoryId: category.id,
        values: {'active': !category.active},
      );
      if (mounted) {
        _showMessage(
          category.active ? 'Categoria desativada.' : 'Categoria ativada.',
        );
      }
      return true;
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _deleteManagedCategory(StoreCategory category) async {
    final store = _store;
    if (store == null || _saving) return false;
    setState(() => _saving = true);
    try {
      await _service.deleteManagedCategory(store.id, category.id);
      if (mounted) {
        _showMessage(
          category.productCount > 0
              ? 'Categoria excluída. Os produtos ficaram sem categoria.'
              : 'Categoria excluída.',
        );
      }
      return true;
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
      return false;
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
    final confirmed = await showAppFullscreenModal<bool>(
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
    final values = await showAppFullscreenModal<Map<String, Object?>>(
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
    final values = await showAppFullscreenModal<Map<String, Object?>>(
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

    final values = await showAppFullscreenModal<Map<String, Object?>>(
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
    final values = await showAppFullscreenModal<Map<String, String>>(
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
    final values = await showAppFullscreenModal<Map<String, String>>(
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
    final confirmed = await showLogoutConfirmationDialog(context);
    if (confirmed != true || !mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  Future<void> _openSupport() async {
    final subject = TextEditingController();
    final message = TextEditingController();
    final send = await showAppFullscreenModal<bool>(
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
    _moreReturnTab = _selectedTab;
    _selectTab(tab);
  }

  void _handleNavigationSelection(int index) {
    _userSelectedSection = true;
    _selectTab(switch (index) {
      0 => 0,
      1 => 1,
      2 => 3,
      _ => 5,
    });
  }

  int get _navigationSelectedIndex {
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

  Future<void> _openStoreServiceRequests() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            StoreServiceRequestsPage(storeService: _service, storeId: store.id),
      ),
    );
  }

  Future<void> _openPharmacyPrescriptionRequests() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PharmacyPrescriptionReviewPage(
          storeService: _service,
          storeId: store.id,
        ),
      ),
    );
  }

  ThemeData _dashboardTheme(ThemeData baseTheme) => baseTheme.copyWith(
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

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final wideLayout = MediaQuery.sizeOf(context).width >= 1000;
    final baseTheme = Theme.of(context);
    final destinations = _currentNavigationDestinations;
    final theme = _dashboardTheme(baseTheme);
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
                        const {6, 7, 8, 9}.contains(_selectedTab)
                    ? IconButton(
                        tooltip: 'Voltar',
                        onPressed: _returnFromMoreDetail,
                        icon: const Icon(Icons.arrow_back_rounded),
                      )
                    : null,
                title: Text(switch (_selectedTab) {
                  1 => 'Pedidos',
                  2 => 'Relatórios',
                  3 => 'Minha loja',
                  4 => _isAndroidDashboard ? 'Conta e suporte' : 'Suporte',
                  5 => 'Mais opções',
                  6 => 'Painel de promoções',
                  7 => 'Pagamentos',
                  8 => 'Serviços e profissionais',
                  9 => 'Agenda e horários',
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
                      key: const ValueKey('merchant-store-details'),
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
                          : const {7, 8, 9}.contains(_selectedTab) &&
                                store != null
                          ? () => _loadStoreContent(store)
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
            : Container(
                decoration: const BoxDecoration(
                  color: AppAppearance.paletteWhite,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppAppearance.radiusSheet),
                  ),
                  boxShadow: [AppAppearance.componentShadow15],
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppAppearance.radiusSheet),
                  ),
                  child: NavigationBar(
                    height: AppAppearance.layoutSize76,
                    backgroundColor: AppAppearance.surface,
                    elevation: AppAppearance.layoutSize0,
                    indicatorColor: BrandColors.primaryContainer,
                    selectedIndex: _navigationSelectedIndex,
                    onDestinationSelected: _handleNavigationSelection,
                    destinations: destinations,
                  ),
                ),
              ),
      ),
    );
  }

  static const _navigationDestinations = [
    NavigationDestination(
      label: 'Hoje',
      icon: FaIcon(FontAwesomeIcons.house),
      selectedIcon: FaIcon(FontAwesomeIcons.house),
    ),
    NavigationDestination(
      label: 'Pedidos',
      icon: FaIcon(FontAwesomeIcons.receipt),
      selectedIcon: FaIcon(FontAwesomeIcons.receipt),
    ),
    NavigationDestination(
      label: 'Minha loja',
      icon: FaIcon(FontAwesomeIcons.store),
      selectedIcon: FaIcon(FontAwesomeIcons.store),
    ),
    NavigationDestination(
      label: 'Mais',
      icon: FaIcon(FontAwesomeIcons.ellipsis),
      selectedIcon: FaIcon(FontAwesomeIcons.ellipsis),
    ),
  ];

  static const _androidNavigationDestinations = [
    NavigationDestination(
      label: 'Hoje',
      icon: FaIcon(FontAwesomeIcons.house),
      selectedIcon: FaIcon(FontAwesomeIcons.house),
    ),
    NavigationDestination(
      label: 'Pedidos',
      icon: FaIcon(FontAwesomeIcons.receipt),
      selectedIcon: FaIcon(FontAwesomeIcons.receipt),
    ),
    NavigationDestination(
      label: 'Minha loja',
      icon: FaIcon(FontAwesomeIcons.store),
      selectedIcon: FaIcon(FontAwesomeIcons.store),
    ),
    NavigationDestination(
      label: 'Mais',
      icon: FaIcon(FontAwesomeIcons.ellipsis),
      selectedIcon: FaIcon(FontAwesomeIcons.ellipsis),
    ),
  ];

  Widget _merchantActionCard({
    required Key key,
    required Object icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) => Material(
    color: AppAppearance.neutralSurface,
    borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 112),
        padding: const EdgeInsets.all(AppAppearance.spacing12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
          border: Border.all(color: BrandColors.inputBorder),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: BrandColors.primaryContainer,
                borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
              ),
              child: SizedBox(
                width: AppAppearance.layoutSize40,
                height: AppAppearance.layoutSize40,
                child: icon is FaIconData
                    ? FaIcon(icon, color: BrandColors.primary)
                    : Icon(icon as IconData, color: BrandColors.primary),
              ),
            ),
            const SizedBox(width: AppAppearance.spacing10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: BrandColors.ink,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing4),
                  Text(
                    subtitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: BrandColors.muted,
                      height: AppAppearance.layoutSize1_25,
                    ),
                  ),
                ],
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

  Widget _merchantHomeCategoryCards() {
    final categories = [
      (
        key: const ValueKey('merchant-category-orders'),
        label: 'Pedidos',
        icon: FontAwesomeIcons.receipt,
        onTap: () => _selectTab(1),
      ),
      (
        key: const ValueKey('merchant-category-products'),
        label: 'Produtos',
        icon: FontAwesomeIcons.boxOpen,
        onTap: () => _selectTab(3),
      ),
      (
        key: const ValueKey('merchant-category-delivery'),
        label: 'Entregadores',
        icon: FontAwesomeIcons.personBiking,
        onTap: _manageCouriers,
      ),
      (
        key: const ValueKey('merchant-category-reports'),
        label: 'Relatórios',
        icon: FontAwesomeIcons.chartLine,
        onTap: () => _openMoreDetail(2),
      ),
      (
        key: const ValueKey('merchant-category-payments'),
        label: 'Pagamentos',
        icon: FontAwesomeIcons.creditCard,
        onTap: () => _openMoreDetail(7),
      ),
    ];
    return SizedBox(
      height: AppAppearance.layoutSize82,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing16,
        ),
        itemCount: categories.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.layoutSize6),
        itemBuilder: (context, index) {
          final category = categories[index];
          return SizedBox(
            width: AppAppearance.layoutSize88,
            child: InkWell(
              key: category.key,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              onTap: category.onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing4,
                  vertical: AppAppearance.spacing7,
                ),
                decoration: BoxDecoration(
                  color: AppAppearance.paletteWhite,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusCardSmall,
                  ),
                  border: Border.all(color: BrandColors.inputBorder),
                  boxShadow: const [AppAppearance.componentShadow15],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FaIcon(
                      category.icon,
                      size: AppAppearance.layoutSize23,
                      color: BrandColors.primary,
                    ),
                    const SizedBox(height: AppAppearance.spacing4),
                    Text(
                      category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: BrandColors.ink,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        fontWeight: AppAppearance.fontWeightSemiBold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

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
                      : OptimizedNetworkImage.network(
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
      padding: const EdgeInsets.fromLTRB(
        AppAppearance.spacing12,
        AppAppearance.spacing10,
        AppAppearance.spacing12,
        AppAppearance.spacing10,
      ),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: BrandColors.inputBorder),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
            child: Material(
              color: AppAppearance.paletteWhite,
              child: Semantics(
                button: true,
                label: 'Atualizar imagem da loja',
                child: InkWell(
                  key: const ValueKey('merchant-store-logo-edit'),
                  onTap: _saving ? null : _updateStoreLogo,
                  child: SizedBox(
                    width: AppAppearance.layoutSize52,
                    height: AppAppearance.layoutSize52,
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
                          OptimizedNetworkImage.network(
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

  Widget _buildHomeTab(StoreData store) {
    final activeOrders = _orders.where(_isActiveOrder).toList(growable: false);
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
                const SizedBox(height: AppAppearance.spacing12),
                _merchantHomeCategoryCards(),
                const SizedBox(height: AppAppearance.spacing10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing16,
                    vertical: AppAppearance.spacing14,
                  ),
                  decoration: BoxDecoration(
                    color: store.status == 'active'
                        ? AppAppearance.positiveSurface
                        : AppAppearance.warningSurface,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusLarge,
                    ),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    children: [
                      FaIcon(
                        store.status == 'active'
                            ? FontAwesomeIcons.circleCheck
                            : FontAwesomeIcons.pause,
                        color: store.status == 'active'
                            ? AppAppearance.positive
                            : AppAppearance.warning,
                        size: AppAppearance.layoutSize22,
                      ),
                      const SizedBox(width: AppAppearance.spacing10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.status == 'active'
                                  ? 'Recebendo pedidos'
                                  : 'Loja pausada',
                              style: TextStyle(
                                color: store.status == 'active'
                                    ? AppAppearance.colorFF188453
                                    : AppAppearance.colorFFB96800,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                fontSize: AppAppearance.fontSizeBody,
                              ),
                            ),
                            Text(
                              store.status == 'active'
                                  ? 'Os clientes podem encontrar e comprar.'
                                  : 'Os pedidos estão temporariamente fechados.',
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
                      onApproveCancellation: _saving
                          ? null
                          : () =>
                                _decideOrderCancellation(order, approve: true),
                      onRejectCancellation: _saving
                          ? null
                          : () =>
                                _decideOrderCancellation(order, approve: false),
                      onConfirmPayment: _saving
                          ? null
                          : () => _confirmOrderPayment(order),
                      onDispatch: _saving ? null : () => _dispatchOrder(order),
                      onSettleCourierFreight: _saving
                          ? null
                          : () => _settleCourierFreight(order),
                      onViewPickupPin: () => _showPickupPin(order),
                      onChat: () => _openStoreOrderChat(order),
                    ),
                if (pendingAppointments > 0) ...[
                  const SizedBox(height: AppAppearance.layoutSize8),
                  _sectionHeader(
                    'Agendamentos aguardando aprovação',
                    actionLabel: 'Analisar',
                    onAction: () => _openMoreDetail(9),
                  ),
                  for (final appointment
                      in _appointments
                          .where((item) => item.status == 'PENDING')
                          .take(2))
                    _merchantAppointmentTile(appointment),
                ],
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
          key: const ValueKey('merchant-more-payments'),
          icon: Icons.payments_outlined,
          title: 'Pagamentos',
          subtitle: 'Configure o Pix e a maquininha da loja.',
          onTap: () => _openMoreDetail(7),
        ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-promotions'),
          icon: Icons.local_offer_rounded,
          title: 'Painel de promoções',
          subtitle: 'Gerencie ofertas e acompanhe resultados.',
          onTap: () => _openMoreDetail(6),
        ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-services'),
          icon: Icons.design_services_outlined,
          title: 'Serviços e profissionais',
          subtitle: 'Cadastre e organize o que sua loja oferece.',
          onTap: () => _openMoreDetail(8),
        ),
        if (_store != null)
          _merchantActionCard(
            key: const ValueKey('merchant-more-dining'),
            icon: Icons.table_restaurant_outlined,
            title: 'Mesas e garçons',
            subtitle: 'Gere QR codes, sessões e acessos da equipe.',
            onTap: () {
              final prefix = context.read<AuthProvider>().isStoreOwner
                  ? '/store-owner'
                  : '/provider';
              context.push(
                '$prefix/stores/${Uri.encodeComponent(_store!.id)}/dining',
                extra: _store,
              );
            },
          ),
        if (_store != null &&
            FreshBuyerStorefrontTheme.isPharmacyType(_store!.type))
          _merchantActionCard(
            key: const ValueKey('merchant-more-prescriptions'),
            icon: Icons.receipt_long_outlined,
            title: 'Receitas para revisar',
            subtitle: 'Acesse os arquivos enviados pelos clientes.',
            onTap: _openPharmacyPrescriptionRequests,
          ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-service-requests'),
          icon: Icons.assignment_outlined,
          title: 'Pedidos de serviço',
          subtitle: 'Responda orçamentos e chamados urgentes.',
          onTap: _openStoreServiceRequests,
        ),
        _merchantActionCard(
          key: const ValueKey('merchant-more-agenda'),
          icon: Icons.calendar_month_outlined,
          title: 'Agenda e horários',
          subtitle: 'Gerencie os horários disponíveis.',
          onTap: () => _openMoreDetail(9),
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
      final request = _storeLinkRequest;
      if (request?.status == 'PENDING') {
        final requestLabel = request!.requestType == 'CREATE'
            ? 'cadastro'
            : 'vínculo';
        return _MessageState(
          icon: Icons.hourglass_top_rounded,
          title: 'Cadastro em análise',
          message:
              'Recebemos o $requestLabel de ${request.storeName}. '
              'A equipe vai conferir os dados antes de liberar o painel.',
          actionLabel: 'Atualizar status',
          onAction: _loadStores,
        );
      }
      if (request?.status == 'APPROVED') {
        return _MessageState(
          icon: Icons.verified_outlined,
          title: 'Vínculo aprovado',
          message:
              'A loja foi aprovada. Atualize para carregar o painel do comerciante.',
          actionLabel: 'Atualizar painel',
          onAction: _loadStores,
        );
      }
      if (request?.status == 'REJECTED') {
        return _MessageState(
          icon: Icons.storefront_outlined,
          title: 'Solicitação não aprovada',
          message: [
            if (request!.reviewReason?.isNotEmpty == true)
              'Motivo: ${request.reviewReason}',
            'Confira os dados e envie uma nova solicitação.',
          ].join('\n'),
          actionLabel: 'Solicitar novamente',
          onAction: _requestStoreLink,
        );
      }
      return _MessageState(
        icon: Icons.storefront_outlined,
        title: 'Nenhuma loja vinculada',
        message:
            'Informe o endereço e os dados do estabelecimento para iniciar o cadastro. '
            'A equipe vai conferir e aprovar antes de liberar o painel.',
        actionLabel: 'Cadastrar estabelecimento',
        onAction: _requestStoreLink,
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
            7 => _buildPaymentsTab(store!),
            8 => _buildServicesTab(store!),
            9 => _buildAvailabilityTab(store!),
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
    final search = _menuSearchQuery.trim().toLowerCase();
    final visibleProducts = _products
        .where((product) {
          if (_menuSelectedCategoryId != null &&
              product.categoryId != _menuSelectedCategoryId) {
            return false;
          }
          if (search.isEmpty) return true;
          return [
            if (store.searchFields.contains('name')) product.name,
            if (store.searchFields.contains('description')) product.description,
            if (store.searchFields.contains('category')) product.category ?? '',
          ].join(' ').toLowerCase().contains(search);
        })
        .toList(growable: false);
    return RefreshIndicator(
      color: _panelAccent,
      onRefresh: () => _loadStoreContent(store),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing16,
              AppAppearance.spacing12,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cardápio',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: BrandColors.ink,
                                    fontWeight:
                                        AppAppearance.fontWeightExtraBold,
                                  ),
                            ),
                            Text(
                              '${_products.length} itens cadastrados',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: BrandColors.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('merchant-edit-store'),
                        tooltip: 'Editar dados da loja',
                        onPressed: _saving ? null : _editStore,
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      FilledButton.icon(
                        key: const ValueKey('merchant-store-add-product'),
                        onPressed: _saving ? null : () => _editProduct(),
                        style: AppAppearance.filledButtonStyle(
                          backgroundColor: BrandColors.primary,
                          foregroundColor: AppAppearance.paletteWhite,
                          minimumSize: const Size(
                            AppAppearance.layoutSize48,
                            AppAppearance.layoutSize48,
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Adicionar'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  TextField(
                    key: const ValueKey('merchant-menu-search'),
                    onChanged: (value) =>
                        setState(() => _menuSearchQuery = value),
                    decoration: InputDecoration(
                      hintText: store.searchHint?.trim().isNotEmpty == true
                          ? store.searchHint!.trim()
                          : 'Buscar produto',
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Categorias',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: BrandColors.ink,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('merchant-manage-categories'),
                        onPressed: _manageCategories,
                        style: AppAppearance.textButtonStyle(
                          minimumSize: const Size(
                            0,
                            AppAppearance.layoutSize48,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppAppearance.spacing4,
                          ),
                        ),
                        child: const Text('Gerenciar'),
                      ),
                      TextButton.icon(
                        key: const ValueKey('menu-category-add'),
                        onPressed: _saving ? null : () => _editCategory(null),
                        icon: const Icon(Icons.add),
                        label: const Text('Adicionar'),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: AppAppearance.layoutSize48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('menu-category-all'),
                          label: const Text('Todas'),
                          selected: _menuSelectedCategoryId == null,
                          onSelected: (_) =>
                              setState(() => _menuSelectedCategoryId = null),
                        ),
                        const SizedBox(width: AppAppearance.spacing8),
                        for (final category in _categories.where(
                          (item) => item.active,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppAppearance.spacing8,
                            ),
                            child: ChoiceChip(
                              key: ValueKey('menu-category-${category.id}'),
                              label: Text(category.name),
                              selected: _menuSelectedCategoryId == category.id,
                              onSelected: (_) => setState(
                                () => _menuSelectedCategoryId = category.id,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  _sectionHeader('Produtos'),
                  if (visibleProducts.isEmpty)
                    const _EmptyPanel(
                      title: 'Nenhum produto encontrado',
                      message:
                          'Tente outra busca ou selecione outra categoria.',
                    ),
                ],
              ),
            ),
          ),
          if (visibleProducts.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing0,
                AppAppearance.spacing16,
                AppAppearance.spacing28,
              ),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  const columns = 2;
                  const spacing = 12.0;
                  final cardWidth =
                      (constraints.crossAxisExtent - spacing * (columns - 1)) /
                      columns;
                  return SliverGrid(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          _merchantProductCard(visibleProducts[index]),
                      childCount: visibleProducts.length,
                    ),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                      mainAxisExtent: (cardWidth / 1.4 + 190)
                          .clamp(280, 600)
                          .toDouble(),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _merchantProductCard(StoreProduct product) => Stack(
    children: [
      Positioned.fill(
        child: FreshBuyerProductCard(
          key: ValueKey('merchant-product-card-${product.id}'),
          backgroundColor: AppAppearance.paletteGrey.shade100,
          product: PlaceCatalogItem(
            productKey: product.id,
            name: product.name,
            description: product.description,
            image: product.imageUrl ?? '',
            price: _money.format(product.priceCents / 100),
            priceOriginal: product.compareAtPriceCents == null
                ? null
                : _money.format(product.compareAtPriceCents! / 100),
            priceCents: product.priceCents,
            promotionId: product.promotionId,
            ratingAvg: product.ratingAvg,
            ratingCount: product.ratingCount,
            category: product.category ?? 'Outros',
            media: product.media,
          ),
          imageCategory: product.category,
          onTap: () => _editProduct(product),
          actionTooltip: 'Editar produto ${product.name}',
          onAction: () => _editProduct(product),
          actionIcon: Icons.edit_outlined,
        ),
      ),
      if (!product.active)
        Positioned(
          left: AppAppearance.spacing8,
          top: AppAppearance.spacing8,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppAppearance.errorSurface,
              borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing8,
                vertical: AppAppearance.spacing4,
              ),
              child: Text('Pausado'),
            ),
          ),
        ),
      Positioned(
        right: AppAppearance.spacing2,
        top: AppAppearance.spacing2,
        child: PopupMenuButton<String>(
          tooltip: 'Mais ações de ${product.name}',
          onSelected: (value) {
            if (value == 'pause') _setProductActive(product, false);
            if (value == 'activate') _setProductActive(product, true);
            if (value == 'archive') _archiveProduct(product);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              key: ValueKey(
                'merchant-product-${product.active ? 'pause' : 'activate'}-${product.id}',
              ),
              value: product.active ? 'pause' : 'activate',
              child: Row(
                children: [
                  Icon(
                    product.active
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline,
                    size: 20,
                  ),
                  const SizedBox(width: AppAppearance.spacing8),
                  Text(product.active ? 'Pausar produto' : 'Reativar produto'),
                ],
              ),
            ),
            PopupMenuItem(
              key: ValueKey('merchant-product-archive-${product.id}'),
              value: 'archive',
              child: const Row(
                children: [
                  Icon(Icons.archive_outlined, size: 20),
                  SizedBox(width: AppAppearance.spacing8),
                  Text('Arquivar produto'),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _buildPaymentsTab(StoreData store) => RefreshIndicator(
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
        Text(
          'Meios de recebimento',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: BrandColors.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        const SizedBox(height: AppAppearance.spacing4),
        Text(
          'Configure como sua loja recebe pagamentos dos clientes.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: BrandColors.muted),
        ),
        const SizedBox(height: AppAppearance.layoutSize16),
        PaymentWalletPanel(
          service: _paymentWalletService,
          contextKey: 'merchant',
          storeId: store.id,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        _mercadoPagoCard(),
        _mercadoPagoPointCard(),
      ],
    ),
  );

  Widget _buildServicesTab(StoreData store) => RefreshIndicator(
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
        Text(
          'Serviços e profissionais',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: BrandColors.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        const SizedBox(height: AppAppearance.spacing4),
        Text(
          'Organize o que sua loja oferece e quem realiza cada atendimento.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: BrandColors.muted),
        ),
        const SizedBox(height: AppAppearance.layoutSize16),
        _profileSection(
          'Serviços',
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('Cadastrar serviço'),
              onTap: _saving ? null : () => _editService(),
            ),
            if (_services.isEmpty)
              const ListTile(
                title: Text('Nenhum serviço cadastrado'),
                subtitle: Text('Cadastre os serviços oferecidos pela loja.'),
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
          ],
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        _profileSection(
          'Profissionais',
          children: [
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: const Text('Cadastrar profissional'),
              onTap: _saving ? null : () => _editProfessional(),
            ),
            if (_professionals.isEmpty)
              const ListTile(
                title: Text('Nenhum profissional cadastrado'),
                subtitle: Text(
                  'Cadastre a equipe que realiza os atendimentos.',
                ),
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
      ],
    ),
  );

  Widget _buildAvailabilityTab(StoreData store) => RefreshIndicator(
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
        Text(
          'Agenda e horários',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: BrandColors.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        const SizedBox(height: AppAppearance.spacing4),
        Text(
          'Defina os horários em que os clientes podem agendar.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: BrandColors.muted),
        ),
        const SizedBox(height: AppAppearance.layoutSize16),
        _profileSection(
          'Horários disponíveis',
          children: [
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('Adicionar horário'),
              subtitle: const Text('Os horários só confirmam após aprovação.'),
              onTap: _saving ? null : _createAvailability,
            ),
            if (_availability.isEmpty)
              const ListTile(
                title: Text('Nenhum horário cadastrado'),
                subtitle: Text(
                  'Adicione horários para permitir novos agendamentos.',
                ),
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
                Tooltip(
                  message: 'Alterar foto do perfil',
                  child: Semantics(
                    button: true,
                    label: 'Alterar foto do perfil',
                    child: Material(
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
                    ),
                  ),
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
              ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: const Text('Pagamentos'),
                subtitle: const Text('Pix online e maquininha Point'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openMoreDetail(7),
              ),
            ],
          ),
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

  Widget _orderExpeditionFilter({
    required Key key,
    required String value,
    required String label,
    required int count,
    bool urgent = false,
  }) {
    final selected = _orderExpeditionFilterValue == value;
    final color = urgent
        ? AppAppearance.appRed
        : selected
        ? BrandColors.primary
        : BrandColors.ink;
    return Material(
      key: key,
      color: selected
          ? BrandColors.primaryContainer
          : AppAppearance.paletteWhite,
      borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
        onTap: () => setState(() => _orderExpeditionFilterValue = value),
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppAppearance.layoutSize48,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
            border: Border.all(
              color: selected ? BrandColors.primary : BrandColors.inputBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Container(
                constraints: const BoxConstraints(
                  minWidth: AppAppearance.layoutSize24,
                  minHeight: AppAppearance.layoutSize24,
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing6,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? BrandColors.primary
                      : urgent
                      ? AppAppearance.appRed
                      : BrandColors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: selected || urgent
                        ? AppAppearance.paletteWhite
                        : BrandColors.primary,
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrdersTab(StoreData store) {
    final activeOrders = _orders.where(_isActiveOrder).toList()
      ..sort(_compareExpeditionOrders);
    final activeOrdersLabel = activeOrders.length == 1
        ? '1 pedido ativo'
        : '${activeOrders.length} pedidos ativos';
    final completedOrders = _orders
        .where((order) => order.status == 'COMPLETED')
        .toList(growable: false);
    final cancelledOrders = _orders
        .where((order) => order.status == 'CANCELLED')
        .toList(growable: false);
    final pendingOrders = activeOrders
        .where((order) => order.status == 'PENDING')
        .length;
    final preparingOrders = activeOrders
        .where(
          (order) => order.status == 'ACCEPTED' || order.status == 'PREPARING',
        )
        .length;
    final readyOrders = activeOrders
        .where(
          (order) =>
              order.status == 'READY_FOR_PICKUP' ||
              order.status == 'OUT_FOR_DELIVERY',
        )
        .length;
    final pendingCount = activeOrders
        .where(
          (order) =>
              order.status == 'CANCELLATION_PENDING' ||
              order.paymentStatus == 'PENDING',
        )
        .length;
    final visibleOrders = switch (_orderExpeditionFilterValue) {
      'PENDING' =>
        activeOrders
            .where((order) => order.status == 'PENDING')
            .toList(growable: false),
      'PREPARING' =>
        activeOrders
            .where(
              (order) =>
                  order.status == 'ACCEPTED' || order.status == 'PREPARING',
            )
            .toList(growable: false),
      'READY' =>
        activeOrders
            .where(
              (order) =>
                  order.status == 'READY_FOR_PICKUP' ||
                  order.status == 'OUT_FOR_DELIVERY',
            )
            .toList(growable: false),
      'PENDING_ACTION' =>
        activeOrders
            .where(
              (order) =>
                  order.status == 'CANCELLATION_PENDING' ||
                  order.paymentStatus == 'PENDING',
            )
            .toList(growable: false),
      'COMPLETED' => completedOrders,
      'CANCELLED' => cancelledOrders,
      _ => activeOrders,
    };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing16,
            AppAppearance.spacing12,
            AppAppearance.spacing16,
            AppAppearance.spacing12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                activeOrdersLabel,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: BrandColors.ink,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(height: AppAppearance.spacing4),
              Text(
                '$pendingOrders novos · $preparingOrders em preparo · '
                '$readyOrders prontos',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: BrandColors.muted),
              ),
              const SizedBox(height: AppAppearance.spacing12),
              SegmentedButton<_OrderViewMode>(
                key: const ValueKey('order-view-mode'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _OrderViewMode.expedition,
                    icon: Icon(Icons.view_list_outlined),
                    label: Text('Expedição'),
                  ),
                  ButtonSegment(
                    value: _OrderViewMode.boards,
                    icon: Icon(Icons.view_kanban_outlined),
                    label: Text('Quadros'),
                  ),
                ],
                selected: {_orderViewMode},
                onSelectionChanged: (selection) {
                  if (selection.isEmpty) return;
                  setState(() => _orderViewMode = selection.first);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (_orderViewMode) {
            _OrderViewMode.expedition => RefreshIndicator(
              color: _panelAccent,
              onRefresh: () => _loadStoreContent(store),
              child: CustomScrollView(
                key: const ValueKey('order-expedition-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing12,
                      ),
                      child: SizedBox(
                        height: AppAppearance.layoutSize48,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            _orderExpeditionFilter(
                              key: const ValueKey('order-filter-all'),
                              value: 'ALL',
                              label: 'Todos',
                              count: activeOrders.length,
                            ),
                            const SizedBox(width: AppAppearance.spacing8),
                            _orderExpeditionFilter(
                              key: const ValueKey('order-filter-pending'),
                              value: 'PENDING',
                              label: 'Novos',
                              count: pendingOrders,
                              urgent: pendingOrders > 0,
                            ),
                            const SizedBox(width: AppAppearance.spacing8),
                            _orderExpeditionFilter(
                              key: const ValueKey('order-filter-preparing'),
                              value: 'PREPARING',
                              label: 'Preparando',
                              count: preparingOrders,
                            ),
                            const SizedBox(width: AppAppearance.spacing8),
                            _orderExpeditionFilter(
                              key: const ValueKey('order-filter-ready'),
                              value: 'READY',
                              label: 'Prontos',
                              count: readyOrders,
                            ),
                            const SizedBox(width: AppAppearance.spacing8),
                            _orderExpeditionFilter(
                              key: const ValueKey(
                                'order-filter-pending-action',
                              ),
                              value: 'PENDING_ACTION',
                              label: 'Pendências',
                              count: pendingCount,
                              urgent: pendingCount > 0,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (visibleOrders.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _EmptyPanel(
                        title: switch (_orderExpeditionFilterValue) {
                          'PENDING' => 'Nenhum pedido novo',
                          'PREPARING' => 'Nada em preparo',
                          'READY' => 'Nenhum pedido pronto',
                          'PENDING_ACTION' => 'Sem pendências',
                          'COMPLETED' => 'Nenhum pedido concluído',
                          'CANCELLED' => 'Nenhum pedido cancelado',
                          _ => 'Nenhum pedido ativo',
                        },
                        message: 'Os pedidos desta etapa aparecerão aqui.',
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        AppAppearance.spacing12,
                        AppAppearance.spacing12,
                        AppAppearance.spacing12,
                        AppAppearance.spacing24,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) =>
                              _buildOrderTile(visibleOrders[index]),
                          childCount: visibleOrders.length,
                        ),
                      ),
                    ),
                  if (_orderExpeditionFilterValue == 'ALL')
                    ..._buildOrderHistorySlivers(
                      completedOrders,
                      cancelledOrders,
                    ),
                ],
              ),
            ),
            _OrderViewMode.boards => _buildOrdersBoard(store, activeOrders),
          },
        ),
      ],
    );
  }

  List<Widget> _buildOrderHistorySlivers(
    List<StoreOrderSummary> completedOrders,
    List<StoreOrderSummary> cancelledOrders,
  ) {
    final slivers = <Widget>[];
    if (completedOrders.isNotEmpty) {
      slivers.add(
        _buildOrderHistorySliver(
          title: 'Finalizados',
          orders: completedOrders,
          bottomPadding: cancelledOrders.isEmpty
              ? AppAppearance.spacing24
              : AppAppearance.spacing12,
        ),
      );
    }
    if (cancelledOrders.isNotEmpty) {
      slivers.add(
        _buildOrderHistorySliver(
          title: 'Cancelados',
          orders: cancelledOrders,
          topPadding: completedOrders.isEmpty ? AppAppearance.spacing12 : 0,
          bottomPadding: AppAppearance.spacing24,
        ),
      );
    }
    return slivers;
  }

  Widget _buildOrderHistorySliver({
    required String title,
    required List<StoreOrderSummary> orders,
    double topPadding = AppAppearance.spacing12,
    double bottomPadding = AppAppearance.spacing24,
  }) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.spacing12,
        topPadding,
        AppAppearance.spacing12,
        bottomPadding,
      ),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == 0) {
            return Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: BrandColors.ink,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            );
          }
          if (index == 1) {
            return const SizedBox(height: AppAppearance.spacing8);
          }
          return _buildOrderTile(orders[index - 2]);
        }, childCount: orders.length + 2),
      ),
    );
  }

  Widget _buildOrdersBoard(
    StoreData store,
    List<StoreOrderSummary> activeOrders,
  ) {
    final lanes = [
      (
        key: 'new',
        title: 'Novos',
        icon: Icons.fiber_new_rounded,
        orders: activeOrders
            .where(
              (order) =>
                  order.status == 'PENDING' && order.paymentStatus != 'PENDING',
            )
            .toList(growable: false),
      ),
      (
        key: 'preparing',
        title: 'Em preparo',
        icon: Icons.soup_kitchen_outlined,
        orders: activeOrders
            .where(
              (order) =>
                  order.status == 'ACCEPTED' || order.status == 'PREPARING',
            )
            .toList(growable: false),
      ),
      (
        key: 'ready',
        title: 'Prontos',
        icon: Icons.task_alt_rounded,
        orders: activeOrders
            .where(
              (order) =>
                  order.status == 'READY_FOR_PICKUP' ||
                  order.status == 'OUT_FOR_DELIVERY',
            )
            .toList(growable: false),
      ),
      (
        key: 'issues',
        title: 'Pendências',
        icon: Icons.warning_amber_rounded,
        orders: activeOrders
            .where(
              (order) =>
                  order.status == 'CANCELLATION_PENDING' ||
                  order.paymentStatus == 'PENDING',
            )
            .toList(growable: false),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final laneWidth = math
            .min(
              _orderBoardLaneMaxWidth,
              math.max(
                AppAppearance.layoutSize280,
                constraints.maxWidth * 0.86,
              ),
            )
            .toDouble();
        return ListView.separated(
          key: const ValueKey('order-board'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing12,
            AppAppearance.spacing4,
            AppAppearance.spacing12,
            AppAppearance.spacing20,
          ),
          itemCount: lanes.length,
          separatorBuilder: (_, _) =>
              const SizedBox(width: AppAppearance.spacing10),
          itemBuilder: (context, index) {
            final lane = lanes[index];
            return SizedBox(
              width: laneWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: BrandColors.background,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusLarge,
                  ),
                  border: Border.all(color: BrandColors.inputBorder),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppAppearance.spacing12),
                      child: Row(
                        children: [
                          Icon(lane.icon, color: BrandColors.primary),
                          const SizedBox(width: AppAppearance.spacing8),
                          Expanded(
                            child: Text(
                              lane.title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: BrandColors.ink,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                            ),
                          ),
                          CircleAvatar(
                            radius: AppAppearance.layoutSize14,
                            backgroundColor: BrandColors.primaryContainer,
                            child: Text(
                              '${lane.orders.length}',
                              style: const TextStyle(
                                color: BrandColors.primary,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: AppAppearance.layoutSize1),
                    Expanded(
                      child: RefreshIndicator(
                        color: _panelAccent,
                        onRefresh: () => _loadStoreContent(store),
                        child: ListView.builder(
                          key: ValueKey('order-board-lane-${lane.key}'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(AppAppearance.spacing8),
                          itemCount: lane.orders.isEmpty
                              ? 1
                              : lane.orders.length,
                          itemBuilder: (context, orderIndex) {
                            if (lane.orders.isEmpty) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: AppAppearance.spacing24,
                                  horizontal: AppAppearance.spacing12,
                                ),
                                child: Text('Nenhum pedido nesta etapa.'),
                              );
                            }
                            return _buildOrderTile(lane.orders[orderIndex]);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildOrderTile(StoreOrderSummary order) => _OrderTile(
    order: order,
    money: _money,
    onAdvance: _saving ? null : () => _advanceOrderStatus(order),
    onCancel: _saving ? null : () => _cancelOrder(order),
    onApproveCancellation: _saving
        ? null
        : () => _decideOrderCancellation(order, approve: true),
    onRejectCancellation: _saving
        ? null
        : () => _decideOrderCancellation(order, approve: false),
    onConfirmPayment: _saving ? null : () => _confirmOrderPayment(order),
    onDispatch: _saving ? null : () => _dispatchOrder(order),
    onSettleCourierFreight: _saving ? null : () => _settleCourierFreight(order),
    onViewPickupPin: () => _showPickupPin(order),
    onChat: () => _openStoreOrderChat(order),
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
    final note = await showAppFullscreenModal<String>(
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

class _OrderTile extends StatelessWidget {
  const _OrderTile({
    required this.order,
    required this.money,
    required this.onAdvance,
    required this.onCancel,
    required this.onApproveCancellation,
    required this.onRejectCancellation,
    required this.onConfirmPayment,
    required this.onDispatch,
    required this.onSettleCourierFreight,
    required this.onViewPickupPin,
    required this.onChat,
  });

  final StoreOrderSummary order;
  final NumberFormat money;
  final VoidCallback? onAdvance;
  final VoidCallback? onCancel;
  final VoidCallback? onApproveCancellation;
  final VoidCallback? onRejectCancellation;
  final VoidCallback? onConfirmPayment;
  final VoidCallback? onDispatch;
  final VoidCallback? onSettleCourierFreight;
  final VoidCallback? onViewPickupPin;
  final VoidCallback? onChat;

  @override
  Widget build(BuildContext context) {
    final nextStatus = _nextOrderStage(order);
    final canCancel = _canCancelOrder(order);
    final elapsed = order.createdAt == null
        ? null
        : DateTime.now().difference(order.createdAt!);
    final elapsedLabel = elapsed == null
        ? null
        : elapsed.inMinutes < 1
        ? 'agora'
        : '${elapsed.inMinutes} min';
    final isUrgent =
        elapsed != null &&
        elapsed.inMinutes >= 10 &&
        const {'PENDING', 'ACCEPTED', 'PREPARING'}.contains(order.status);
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
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        side: BorderSide(
          color: isUrgent
              ? AppAppearance.appRed.withValues(alpha: 0.35)
              : AppAppearance.storefrontBorder,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: isUrgent
                  ? AppAppearance.appRed
                  : _orderStatusColor(order.status),
              width: AppAppearance.layoutSize4,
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
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppAppearance.spacing8,
                      runSpacing: AppAppearance.spacing4,
                      children: [
                        Text(
                          '#${order.id.substring(0, order.id.length.clamp(0, 8).toInt()).toUpperCase()}',
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeBodyLarge,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        if (elapsedLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing8,
                              vertical: AppAppearance.spacing4,
                            ),
                            decoration: BoxDecoration(
                              color: isUrgent
                                  ? AppAppearance.errorSurface
                                  : BrandColors.primaryContainer,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusPill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FaIcon(
                                  FontAwesomeIcons.clock,
                                  size: AppAppearance.layoutSize12,
                                  color: isUrgent
                                      ? AppAppearance.appRed
                                      : BrandColors.primary,
                                ),
                                const SizedBox(width: AppAppearance.spacing4),
                                Text(
                                  elapsedLabel,
                                  style: TextStyle(
                                    color: isUrgent
                                        ? AppAppearance.appRed
                                        : BrandColors.primary,
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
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
              if (onChat != null) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: onChat,
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    label: const Text('Conversar com o cliente'),
                  ),
                ),
              ],
              if (order.status == 'CANCELLATION_PENDING' &&
                  order.cancellationApprovalRequired) ...[
                const SizedBox(height: AppAppearance.layoutSize10),
                const Text(
                  'O cliente solicitou o cancelamento deste pedido.',
                  style: TextStyle(
                    color: AppAppearance.colorFFB96800,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: onRejectCancellation,
                        child: const Text('Recusar'),
                      ),
                    ),
                    const SizedBox(width: AppAppearance.spacing8),
                    Expanded(
                      child: FilledButton(
                        onPressed: onApproveCancellation,
                        style: AppAppearance.filledButtonStyle(
                          backgroundColor: AppAppearance.paletteRed,
                          foregroundColor: AppAppearance.paletteWhite,
                        ),
                        child: const Text('Aceitar cancelamento'),
                      ),
                    ),
                  ],
                ),
              ] else if (order.status == 'CANCELLATION_PENDING') ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                const Text(
                  'Cancelamento automático em processamento.',
                  style: TextStyle(color: AppAppearance.storefrontMuted),
                ),
              ],
              const Divider(height: AppAppearance.layoutSize20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.orderChannel == 'STORE'
                          ? order.deliveryMethod == 'DELIVERY'
                                ? 'Entrega'
                                : 'Retirada'
                          : 'Mesa: ${order.tableLabel ?? 'Pedido por QR'}',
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
                    _HoldToAdvanceButton(
                      nextStatus: nextStatus,
                      color: _orderStatusColor(nextStatus),
                      onComplete: onAdvance,
                    ),
                    const SizedBox(width: AppAppearance.spacing12),
                    Expanded(
                      child: Text(
                        'Segure por 3 segundos para marcar como ${_statusLabel(nextStatus)}.',
                        style: const TextStyle(
                          color: AppAppearance.storefrontMuted,
                        ),
                      ),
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

class _ProductEditorResult {
  const _ProductEditorResult({required this.values, required this.mediaOrder});

  final Map<String, Object?> values;
  final List<_ProductMediaDraft> mediaOrder;
}

class _PendingProductMedia {
  const _PendingProductMedia({
    required this.key,
    required this.file,
    required this.mediaType,
    required this.contentType,
    required this.sizeBytes,
    this.previewBytes,
  });

  final String key;
  final XFile file;
  final String mediaType;
  final String contentType;
  final int sizeBytes;
  final Uint8List? previewBytes;
}

class _ProductMediaDraft {
  _ProductMediaDraft.saved(StoreProductMedia media)
    : key = media.id,
      savedMedia = media,
      pendingMedia = null;

  _ProductMediaDraft.pending(_PendingProductMedia media)
    : key = media.key,
      savedMedia = null,
      pendingMedia = media;

  final String key;
  final StoreProductMedia? savedMedia;
  final _PendingProductMedia? pendingMedia;

  bool get isVideo => savedMedia?.isVideo ?? pendingMedia?.mediaType == 'VIDEO';
}

class _ProductEditorSheet extends StatefulWidget {
  const _ProductEditorSheet({this.product, required this.categories});

  final StoreProduct? product;
  final List<StoreCategory> categories;

  @override
  State<_ProductEditorSheet> createState() => _ProductEditorSheetState();
}

class _ProductEditorSheetState extends State<_ProductEditorSheet> {
  static const _keepCurrentCategory = '__keep_current_category__';

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _stock;
  final _mediaPicker = MediaSelectionService();
  final List<_VariantDraft> _variants = [];
  final List<_ProductMediaDraft> _mediaItems = [];
  Key _categoryFieldKey = UniqueKey();
  String? _mediaSelectionError;
  bool _trackInventory = false;
  bool _active = true;
  bool _pickingMedia = false;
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
    _stock = TextEditingController(text: '${product?.stockQuantity ?? 0}');
    _trackInventory = product?.trackInventory ?? false;
    _active = product?.active ?? true;
    _categoryId = product?.categoryId;
    final legacyImageUrl = product?.imageUrl?.trim();
    final savedMedia = [...?product?.media]
      ..sort((first, second) => first.position.compareTo(second.position));
    if (savedMedia.isNotEmpty) {
      _mediaItems.addAll(savedMedia.map(_ProductMediaDraft.saved));
    } else if (product != null &&
        legacyImageUrl != null &&
        legacyImageUrl.isNotEmpty) {
      _mediaItems.add(
        _ProductMediaDraft.saved(
          StoreProductMedia(
            id: '${product.id}:legacy-image',
            mediaType: 'IMAGE',
            url: legacyImageUrl,
          ),
        ),
      );
    }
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
    _stock.dispose();
    for (final variant in _variants) {
      variant.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _ProductEditorResult(
        values: {
          'name': _name.text.trim(),
          'description': _description.text.trim(),
          'priceCents': _parseMoney(_price.text),
          'imageUrl': widget.product?.imageUrl,
          'categoryId': _categoryId,
          'trackInventory': _trackInventory,
          'stockQuantity': _trackInventory ? int.parse(_stock.text.trim()) : 0,
          'active': _active,
          'variants': [for (final variant in _variants) variant.toJson()],
        },
        mediaOrder: List.unmodifiable(_mediaItems),
      ),
    );
  }

  Future<void> _pickProductPhotos({
    required MediaSource source,
    int? replaceIndex,
  }) async {
    if (_pickingMedia ||
        (replaceIndex == null && _mediaItems.length >= 10) ||
        (replaceIndex != null &&
            (replaceIndex < 0 ||
                replaceIndex >= _mediaItems.length ||
                _mediaItems[replaceIndex].isVideo))) {
      return;
    }
    setState(() {
      _pickingMedia = true;
      _mediaSelectionError = null;
    });
    try {
      final List<XFile> files;
      final selectionLimit = replaceIndex == null ? 10 - _mediaItems.length : 1;
      if (source == MediaSource.gallery) {
        files = await _mediaPicker.pickImages(
          limit: selectionLimit,
          imageQuality: 82,
          maxWidth: 1280,
          maxHeight: 1280,
        );
      } else {
        final file = await InAppCameraPage.capture(
          context,
          allowedModes: const {CameraCaptureMode.photo},
          imageQuality: 82,
          maxWidth: 1280,
          maxHeight: 1280,
        );
        files = file == null ? const [] : [file];
      }
      if (files.isEmpty || !mounted) return;
      if (replaceIndex != null && files.length > 1) {
        throw const FormatException('Escolha apenas uma foto para substituir.');
      }

      final newMedia = <_ProductMediaDraft>[];
      for (final file in files) {
        if (replaceIndex == null &&
            _mediaItems.length + newMedia.length >= 10) {
          throw const FormatException(
            'Um produto pode ter no máximo 10 mídias.',
          );
        }
        final contentType = _imageContentTypeFor(file);
        if (contentType == null ||
            !const {
              'image/jpeg',
              'image/png',
              'image/webp',
            }.contains(contentType)) {
          throw const FormatException('Use uma imagem JPG, PNG ou WEBP.');
        }
        final fileSize = await file.length();
        if (fileSize <= 0 || fileSize > 5 * 1024 * 1024) {
          throw const FormatException('Cada imagem deve ter até 5 MB.');
        }
        final previewBytes = await file.readAsBytes();
        newMedia.add(
          _ProductMediaDraft.pending(
            _PendingProductMedia(
              key:
                  'pending-${DateTime.now().microsecondsSinceEpoch}-${newMedia.length}',
              file: file,
              mediaType: 'IMAGE',
              contentType: contentType,
              sizeBytes: fileSize,
              previewBytes: previewBytes,
            ),
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        if (replaceIndex == null) {
          _mediaItems.addAll(newMedia);
        } else {
          _mediaItems[replaceIndex] = newMedia.single;
        }
        _mediaSelectionError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mediaSelectionError = error is FormatException
            ? error.message
            : 'Não foi possível acessar as fotos. Verifique a permissão e tente novamente.';
      });
    } finally {
      if (mounted) setState(() => _pickingMedia = false);
    }
  }

  Future<void> _pickProductVideo({required MediaSource source}) async {
    if (_pickingMedia || _mediaItems.length >= 10) return;
    setState(() {
      _pickingMedia = true;
      _mediaSelectionError = null;
    });
    try {
      final file = source == MediaSource.gallery
          ? await _mediaPicker.pickVideo(
              maxDuration: const Duration(minutes: 2),
            )
          : await InAppCameraPage.capture(
              context,
              allowedModes: const {CameraCaptureMode.video},
              maxVideoDuration: const Duration(minutes: 2),
            );
      if (file == null || !mounted) return;
      final contentType = _videoContentTypeFor(file);
      if (contentType == null) {
        throw const FormatException('Use um vídeo MP4 ou MOV.');
      }
      final sizeBytes = await file.length();
      if (sizeBytes <= 0 || sizeBytes > 1024 * 1024 * 1024) {
        throw const FormatException('O vídeo deve ter até 1 GB.');
      }
      setState(() {
        _mediaItems.add(
          _ProductMediaDraft.pending(
            _PendingProductMedia(
              key: 'pending-${DateTime.now().microsecondsSinceEpoch}',
              file: file,
              mediaType: 'VIDEO',
              contentType: contentType,
              sizeBytes: sizeBytes,
            ),
          ),
        );
        _mediaSelectionError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mediaSelectionError = error is FormatException
            ? error.message
            : 'Não foi possível acessar o vídeo. Verifique a permissão e tente novamente.';
      });
    } finally {
      if (mounted) setState(() => _pickingMedia = false);
    }
  }

  void _moveProductMedia(int index, int direction) {
    final target = index + direction;
    if (target < 0 || target >= _mediaItems.length) return;
    setState(() {
      final item = _mediaItems.removeAt(index);
      _mediaItems.insert(target, item);
    });
  }

  Widget _productMediaPreview(_ProductMediaDraft media) {
    final pending = media.pendingMedia;
    if (media.isVideo) {
      return const ColoredBox(
        color: AppAppearance.appearanceColorFF171717,
        child: Center(
          child: Icon(
            Icons.play_circle_outline_rounded,
            color: AppAppearance.paletteWhite,
            size: 38,
          ),
        ),
      );
    }
    if (pending?.previewBytes != null) {
      return Image.memory(
        pending!.previewBytes!,
        fit: BoxFit.cover,
        cacheWidth: 1080,
      );
    }
    final url = media.savedMedia?.url;
    if (url == null || url.isEmpty) {
      return const Center(child: Icon(Icons.image_outlined));
    }
    return OptimizedNetworkImage.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 1080,
      errorBuilder: (_, _, _) =>
          const Center(child: Icon(Icons.broken_image_outlined)),
    );
  }

  String _productMediaName(_ProductMediaDraft media) {
    if (media.isVideo) return media.pendingMedia?.file.name ?? 'Vídeo salvo';
    return media.pendingMedia?.file.name ?? 'Foto do produto';
  }

  String _productMediaSize(_ProductMediaDraft media) {
    final size = media.pendingMedia?.sizeBytes ?? media.savedMedia?.sizeBytes;
    if (size == null) return media.isVideo ? 'Vídeo atual' : 'Imagem atual';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _productMediaSection(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Fotos e vídeos',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: BrandColors.ink,
          fontWeight: AppAppearance.fontWeightExtraBold,
        ),
      ),
      const SizedBox(height: AppAppearance.spacing4),
      Text(
        'Até 10 mídias. Vídeos de até 2 minutos e 1 GB.',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: BrandColors.muted),
      ),
      const SizedBox(height: AppAppearance.spacing8),
      LayoutBuilder(
        builder: (context, constraints) {
          final cellWidth = (constraints.maxWidth - AppAppearance.spacing8) / 2;
          Widget actionButton({
            required Key key,
            required IconData icon,
            required String label,
            required VoidCallback? onPressed,
          }) => OutlinedButton.icon(
            key: key,
            onPressed: onPressed,
            style: AppAppearance.outlinedButtonStyle(
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: Icon(icon, size: 16),
            label: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppAppearance.fontSizeSmall),
            ),
          );

          return GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: AppAppearance.spacing8,
            mainAxisSpacing: AppAppearance.spacing8,
            childAspectRatio: cellWidth / 48,
            children: [
              actionButton(
                key: const ValueKey('product-media-gallery-photos'),
                icon: Icons.photo_library_outlined,
                label: 'Fotos da galeria',
                onPressed: _pickingMedia || _mediaItems.length >= 10
                    ? null
                    : () => _pickProductPhotos(source: MediaSource.gallery),
              ),
              actionButton(
                key: const ValueKey('product-media-camera-photo'),
                icon: Icons.camera_alt_outlined,
                label: 'Tirar foto',
                onPressed: _pickingMedia || _mediaItems.length >= 10
                    ? null
                    : () => _pickProductPhotos(source: MediaSource.camera),
              ),
              actionButton(
                key: const ValueKey('product-media-gallery-video'),
                icon: Icons.video_library_outlined,
                label: 'Vídeo da galeria',
                onPressed: _pickingMedia || _mediaItems.length >= 10
                    ? null
                    : () => _pickProductVideo(source: MediaSource.gallery),
              ),
              actionButton(
                key: const ValueKey('product-media-camera-video'),
                icon: Icons.videocam_outlined,
                label: 'Gravar vídeo',
                onPressed: _pickingMedia || _mediaItems.length >= 10
                    ? null
                    : () => _pickProductVideo(source: MediaSource.camera),
              ),
            ],
          );
        },
      ),
      if (_pickingMedia)
        const Padding(
          padding: EdgeInsets.all(AppAppearance.spacing8),
          child: LinearProgressIndicator(),
        ),
      if (_mediaSelectionError != null)
        Padding(
          padding: const EdgeInsets.only(top: AppAppearance.spacing8),
          child: Text(
            _mediaSelectionError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (_mediaItems.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
          child: Text('Nenhuma mídia adicionada.'),
        )
      else
        LayoutBuilder(
          builder: (context, constraints) => SizedBox(
            height: 260,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _mediaItems.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: AppAppearance.spacing8),
              itemBuilder: (context, index) {
                final media = _mediaItems[index];
                return Container(
                  key: ValueKey(media.key),
                  width: constraints.maxWidth,
                  padding: const EdgeInsets.all(AppAppearance.layoutSize0_8),
                  decoration: BoxDecoration(
                    color: AppAppearance.surface,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusMedium,
                    ),
                    border: Border.all(color: BrandColors.inputBorder),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusSmall,
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _productMediaPreview(media),
                              if (!media.isVideo)
                                Positioned(
                                  top: AppAppearance.spacing8,
                                  right: AppAppearance.spacing8,
                                  child: Material(
                                    color: AppAppearance.paletteBlack54,
                                    shape: const CircleBorder(),
                                    child: IconButton(
                                      key: ValueKey(
                                        'product-media-edit-${media.key}',
                                      ),
                                      tooltip: 'Editar foto',
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 48,
                                            height: 48,
                                          ),
                                      padding: EdgeInsets.zero,
                                      onPressed: _pickingMedia
                                          ? null
                                          : () => _pickProductPhotos(
                                              source: MediaSource.gallery,
                                              replaceIndex: index,
                                            ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        color: AppAppearance.paletteWhite,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing6,
                        ),
                        child: Text(
                          _productMediaName(media),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing6,
                        ),
                        child: Text(
                          '${media.isVideo ? 'Vídeo' : 'Foto'} · ${_productMediaSize(media)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing6,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              tooltip: 'Mover para a esquerda',
                              constraints: const BoxConstraints.tightFor(
                                width: 48,
                                height: 48,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: _pickingMedia || index == 0
                                  ? null
                                  : () => _moveProductMedia(index, -1),
                              icon: const Icon(
                                Icons.chevron_left_rounded,
                                size: 16,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remover mídia',
                              constraints: const BoxConstraints.tightFor(
                                width: 48,
                                height: 48,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: _pickingMedia
                                  ? null
                                  : () => setState(
                                      () => _mediaItems.removeAt(index),
                                    ),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Mover para a direita',
                              constraints: const BoxConstraints.tightFor(
                                width: 48,
                                height: 48,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed:
                                  _pickingMedia ||
                                      index == _mediaItems.length - 1
                                  ? null
                                  : () => _moveProductMedia(index, 1),
                              icon: const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
    ],
  );
  void _addVariant() {
    setState(() => _variants.add(_VariantDraft()));
  }

  void _removeVariant(int index) {
    setState(() {
      _variants.removeAt(index).dispose();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.background,
    appBar: AppBar(
      backgroundColor: AppAppearance.surface,
      foregroundColor: BrandColors.ink,
      title: Text(
        widget.product == null ? 'Novo produto' : 'Editar produto',
        style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
      ),
      leading: IconButton(
        tooltip: 'Fechar',
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.arrow_back),
      ),
    ),
    body: Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing16,
          AppAppearance.spacing24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _productMediaSection(context),
            const SizedBox(height: AppAppearance.layoutSize16),
            _field(_name, 'Nome do produto', required: true),
            const SizedBox(height: AppAppearance.layoutSize4),
            Text(
              'Detalhes',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: BrandColors.ink,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing8),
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
            KeyedSubtree(
              key: const ValueKey('product-category-field'),
              child: DropdownButtonFormField<String?>(
                key: _categoryFieldKey,
                initialValue: _categoryId,
                decoration: const InputDecoration(labelText: 'Categoria'),
                isExpanded: true,
                items: [
                  if (widget.product != null)
                    const DropdownMenuItem<String?>(
                      value: _keepCurrentCategory,
                      child: Text('Manter categoria atual'),
                    ),
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Sem categoria'),
                  ),
                  for (final category in widget.categories.where(
                    (item) => item.active || item.id == _categoryId,
                  ))
                    DropdownMenuItem<String?>(
                      value: category.id,
                      child: Text(
                        category.active
                            ? category.name
                            : '${category.name} (inativa)',
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == _keepCurrentCategory) {
                    setState(() => _categoryFieldKey = UniqueKey());
                    return;
                  }
                  setState(() => _categoryId = value);
                },
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Tamanhos e opções',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeBodyLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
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
            Material(
              color: BrandColors.primaryContainer,
              borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing12,
                ),
                title: const Text(
                  'Controlar estoque',
                  style: TextStyle(fontWeight: AppAppearance.fontWeightBold),
                ),
                subtitle: const Text('A vitrine mostra quando o item acaba.'),
                value: _trackInventory,
                onChanged: (value) => setState(() => _trackInventory = value),
              ),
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
            const SizedBox(height: AppAppearance.layoutSize12),
            Material(
              color: _active
                  ? AppAppearance.positiveSurface
                  : AppAppearance.errorSurface,
              borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing12,
                ),
                title: const Text(
                  'Disponível na loja',
                  style: TextStyle(fontWeight: AppAppearance.fontWeightBold),
                ),
                subtitle: Text(
                  _active
                      ? 'Este produto aparece para os clientes.'
                      : 'Este produto fica oculto da vitrine.',
                ),
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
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
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
    child: TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      onChanged: onChanged,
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
  static const _searchFieldLabels = <String, String>{
    'name': 'Nome do produto',
    'description': 'Descrição',
    'category': 'Categoria',
  };

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _description;
  late final TextEditingController _whatsapp;
  late final TextEditingController _fee;
  late final TextEditingController _freeDistance;
  late final TextEditingController _website;
  late final TextEditingController _logoImage;
  late final TextEditingController _heroImage;
  late final TextEditingController _coverImage;
  late final TextEditingController _searchHint;
  late Set<String> _searchFields;
  late bool _deliveryEnabled;
  late bool _pickupEnabled;
  late bool _bookingEnabled;
  late bool _hasPreparedFoodMenu;
  late String _brandColor;
  late String _deliveryFeeMode;
  String? _searchFieldsError;

  bool get _foodMenuInferredFromCategory {
    final store = widget.store;
    return isFoodMenuType(store.type) ||
        isFoodMenuType(store.businessCategoryId ?? '') ||
        isFoodMenuType(store.businessCategoryName ?? '') ||
        isFoodMenuType(store.categoryName ?? '');
  }

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    _name = TextEditingController(text: store.name);
    _address = TextEditingController(text: store.location.address);
    _description = TextEditingController(text: store.description ?? '');
    _whatsapp = TextEditingController(text: store.whatsapp ?? '');
    _fee = TextEditingController(text: _moneyField(store.deliveryFeeCents));
    _freeDistance = TextEditingController(
      text: _distanceField(store.deliveryFreeDistanceMeters),
    );
    _website = TextEditingController(text: store.website ?? '');
    _logoImage = TextEditingController(text: store.logoImage ?? '');
    _heroImage = TextEditingController(text: store.heroImage ?? '');
    _coverImage = TextEditingController(text: store.coverImage ?? '');
    _searchHint = TextEditingController(text: store.searchHint ?? '');
    _searchFields = store.searchFields.toSet();
    _deliveryEnabled = store.deliveryEnabled;
    _pickupEnabled = store.pickupEnabled;
    _bookingEnabled = store.bookingEnabled;
    _hasPreparedFoodMenu =
        store.hasPreparedFoodMenu || _foodMenuInferredFromCategory;
    final normalizedBrandColor = store.brandColor.toLowerCase();
    _brandColor = RegExp(r'^#[0-9a-f]{6}$').hasMatch(normalizedBrandColor)
        ? normalizedBrandColor
        : '#6426d6';
    _deliveryFeeMode = store.deliveryFeeMode;
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _description.dispose();
    _whatsapp.dispose();
    _fee.dispose();
    _freeDistance.dispose();
    _website.dispose();
    _logoImage.dispose();
    _heroImage.dispose();
    _coverImage.dispose();
    _searchHint.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    if (_searchFields.isEmpty) {
      setState(
        () => _searchFieldsError = 'Selecione pelo menos um campo de busca.',
      );
      return;
    }
    Navigator.pop(context, <String, Object?>{
      'name': _name.text.trim(),
      'address': _address.text.trim(),
      'description': _description.text.trim(),
      'whatsapp': _whatsapp.text.trim(),
      'bookingEnabled': _bookingEnabled,
      'hasPreparedFoodMenu': _hasPreparedFoodMenu,
      'pickupEnabled': _pickupEnabled,
      'brandColor': _brandColor,
      'logoImage': _logoImage.text.trim(),
      'heroImage': _heroImage.text.trim(),
      'coverImage': _coverImage.text.trim(),
      'searchHint': _searchHint.text.trim(),
      'searchFields': [
        for (final field in _searchFieldLabels.keys)
          if (_searchFields.contains(field)) field,
      ],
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

  String? _validateOptionalHttpsUrl(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty) {
      return 'Informe um endereço HTTPS válido.';
    }
    return null;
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
            _settingField(
              _address,
              'Endereço da loja',
              validator: (value) {
                final address = value?.trim() ?? '';
                if (address.length > 300) {
                  return 'Use até 300 caracteres.';
                }
                return null;
              },
            ),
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
            _settingField(
              _heroImage,
              'Foto de destaque (URL HTTPS, opcional)',
              validator: _validateOptionalHttpsUrl,
            ),
            _settingField(
              _coverImage,
              'Outra foto de destaque (URL HTTPS, opcional)',
              validator: _validateOptionalHttpsUrl,
            ),
            const SizedBox(height: AppAppearance.spacing4),
            Text(
              'Busca no catálogo',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing4),
            Text(
              'Defina o texto da busca e quais informações dos produtos '
              'serão pesquisadas.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            _settingField(
              _searchHint,
              'Texto mostrado no campo de busca',
              validator: (value) => (value?.trim().length ?? 0) > 80
                  ? 'Use até 80 caracteres.'
                  : null,
            ),
            for (final entry in _searchFieldLabels.entries)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value),
                value: _searchFields.contains(entry.key),
                onChanged: (value) {
                  setState(() {
                    if (value) {
                      _searchFields.add(entry.key);
                    } else {
                      _searchFields.remove(entry.key);
                    }
                    _searchFieldsError = null;
                  });
                },
              ),
            if (_searchFieldsError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppAppearance.spacing8),
                child: Text(
                  _searchFieldsError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Este negócio oferece cardápio de alimentos preparados',
              ),
              subtitle: const Text(
                'Clientes verão o feed de pratos como vitrine da loja.',
              ),
              value: _hasPreparedFoodMenu,
              onChanged: _foodMenuInferredFromCategory
                  ? null
                  : (value) => setState(() => _hasPreparedFoodMenu = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aceita agendamentos com confirmação automática'),
              value: _bookingEnabled,
              onChanged: (value) => setState(() => _bookingEnabled = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Oferece entrega'),
              value: _deliveryEnabled,
              onChanged: (value) => setState(() => _deliveryEnabled = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aceita retirada na loja'),
              value: _pickupEnabled,
              onChanged: (value) => setState(() => _pickupEnabled = value),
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

String? _videoContentTypeFor(XFile file) {
  final mimeType = file.mimeType?.toLowerCase();
  if (mimeType == 'video/mp4' || mimeType == 'video/quicktime') {
    return mimeType;
  }
  final extension = file.path.toLowerCase().split('.').last;
  return switch (extension) {
    'mp4' || 'm4v' => 'video/mp4',
    'mov' => 'video/quicktime',
    _ => null,
  };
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

bool _isRestaurantStore(StoreData store) {
  final type = store.type.trim().toLowerCase();
  if (const {'food', 'restaurant'}.contains(type)) return true;
  final category = store.categoryName?.trim().toLowerCase() ?? '';
  return category.contains('restaurante') ||
      category.contains('restaurant') ||
      category.contains('lanchonete') ||
      category.contains('cafeteria');
}

int _compareExpeditionOrders(StoreOrderSummary left, StoreOrderSummary right) {
  final leftPriority = _expeditionPriority(left);
  final rightPriority = _expeditionPriority(right);
  if (leftPriority != rightPriority) {
    return leftPriority.compareTo(rightPriority);
  }

  final leftCreatedAt = left.createdAt;
  final rightCreatedAt = right.createdAt;
  if (leftCreatedAt == null) return rightCreatedAt == null ? 0 : 1;
  if (rightCreatedAt == null) return -1;
  return leftCreatedAt.compareTo(rightCreatedAt);
}

int _expeditionPriority(StoreOrderSummary order) {
  if (order.status == 'CANCELLATION_PENDING' ||
      order.paymentStatus == 'PENDING') {
    return 0;
  }
  return switch (order.status) {
    'PENDING' => 1,
    'ACCEPTED' || 'PREPARING' => 2,
    'READY_FOR_PICKUP' || 'OUT_FOR_DELIVERY' => 3,
    _ => 4,
  };
}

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

class _CategoryLocalImage {
  const _CategoryLocalImage({required this.bytes, required this.contentType});

  final Uint8List bytes;
  final String contentType;
}

class _StoreCategoryEditResult {
  const _StoreCategoryEditResult({
    required this.values,
    this.image,
    this.commonsImagePageId,
    this.orderedCategoryIds,
  });

  final Map<String, Object?> values;
  final _CategoryLocalImage? image;
  final int? commonsImagePageId;
  final List<String?>? orderedCategoryIds;
}

class _CategoryOrderEntry {
  const _CategoryOrderEntry({
    required this.categoryId,
    required this.name,
    required this.isBeingEdited,
    this.active = true,
  });

  final String? categoryId;
  final String name;
  final bool isBeingEdited;
  final bool active;
}

class _CategoryOrderResult {
  const _CategoryOrderResult(this.categoryIds);

  final List<String?> categoryIds;
}

class _StoreCategoryReorderPage extends StatefulWidget {
  const _StoreCategoryReorderPage({required this.entries});

  final List<_CategoryOrderEntry> entries;

  @override
  State<_StoreCategoryReorderPage> createState() =>
      _StoreCategoryReorderPageState();
}

class _StoreCategoryReorderPageState extends State<_StoreCategoryReorderPage> {
  late final List<_CategoryOrderEntry> _entries = List.of(widget.entries);
  late final Color _primary = Theme.of(context).colorScheme.primary;
  late final Color _onSurface = Theme.of(context).colorScheme.onSurface;
  late final Color _surface = Theme.of(context).colorScheme.surface;

  void _moveEditedCategoryTo(int position) {
    final currentPosition = _entries.indexWhere((entry) => entry.isBeingEdited);
    if (currentPosition < 0 || currentPosition == position) return;
    setState(() {
      final editedEntry = _entries.removeAt(currentPosition);
      _entries.insert(position.clamp(0, _entries.length).toInt(), editedEntry);
    });
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      final entry = _entries.removeAt(oldIndex);
      _entries.insert(newIndex, entry);
    });
  }

  Widget _categoryRow(int index) {
    final entry = _entries[index];
    final status = entry.isBeingEdited
        ? 'Categoria em edição'
        : entry.active
        ? 'Ativa'
        : 'Inativa';
    return Container(
      key: ValueKey(entry.categoryId ?? 'new-category-order-placeholder'),
      margin: const EdgeInsets.only(bottom: AppAppearance.spacing8),
      decoration: BoxDecoration(
        color: entry.isBeingEdited
            ? Theme.of(context).colorScheme.primaryContainer
            : _surface,
        border: Border.all(
          color: entry.isBeingEdited
              ? _primary
              : Theme.of(context).colorScheme.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing8,
          vertical: AppAppearance.spacing8,
        ),
        child: Row(
          children: [
            Semantics(
              button: true,
              label:
                  'Mover ${entry.isBeingEdited ? 'esta categoria' : 'a categoria em edição'} '
                  'para a posição ${index + 1}',
              child: InkWell(
                key: ValueKey('category-order-position-$index'),
                onTap: () => _moveEditedCategoryTo(index),
                borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: AppAppearance.layoutSize48,
                    minHeight: AppAppearance.layoutSize48,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: entry.isBeingEdited
                        ? _primary
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusInput,
                    ),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      color: entry.isBeingEdited
                          ? Theme.of(context).colorScheme.onPrimary
                          : _onSurface,
                      fontWeight: AppAppearance.fontWeightBold,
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
                    entry.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _onSurface,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing4),
                  Text(
                    status,
                    style: TextStyle(
                      color: entry.isBeingEdited ? _primary : _onSurface,
                    ),
                  ),
                ],
              ),
            ),
            ReorderableDragStartListener(
              index: index,
              child: Semantics(
                label: 'Arrastar para reordenar',
                child: SizedBox(
                  width: AppAppearance.layoutSize48,
                  height: AppAppearance.layoutSize48,
                  child: Icon(Icons.drag_handle, color: _onSurface),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Reordenar categorias'),
      foregroundColor: _onSurface,
      backgroundColor: _surface,
    ),
    backgroundColor: Theme.of(context).colorScheme.surface,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppAppearance.spacing12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(
                  AppAppearance.radiusCardSmall,
                ),
              ),
              child: Text(
                'Toque em um número para mover a categoria em edição para '
                'essa posição, ou arraste pelo ícone. A lista é a prévia '
                'da ordem que seus clientes verão.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing12,
              ),
              buildDefaultDragHandles: false,
              itemCount: _entries.length,
              onReorderItem: _reorder,
              itemBuilder: (_, index) => _categoryRow(index),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(
                  _CategoryOrderResult(
                    _entries
                        .map((entry) => entry.categoryId)
                        .toList(growable: false),
                  ),
                ),
                icon: const Icon(Icons.check),
                label: const Text('Usar esta ordem'),
                style: AppAppearance.filledButtonStyle(
                  backgroundColor: _primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  minimumSize: const Size.fromHeight(
                    AppAppearance.layoutSize48,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _StoreCategoryManagementPage extends StatefulWidget {
  const _StoreCategoryManagementPage({
    required this.categories,
    required this.products,
    required this.storeType,
    required this.loadCategories,
    required this.editCategory,
    required this.toggleCategoryActive,
    required this.deleteCategory,
    required this.reorderCategories,
    required this.errorMessage,
  });

  final List<StoreCategory> categories;
  final List<StoreProduct> products;
  final String storeType;
  final Future<List<StoreCategory>> Function() loadCategories;
  final Future<bool> Function(StoreCategory?, List<StoreCategory>) editCategory;
  final Future<bool> Function(StoreCategory) toggleCategoryActive;
  final Future<bool> Function(StoreCategory) deleteCategory;
  final Future<void> Function(List<String>) reorderCategories;
  final String Function(Object) errorMessage;

  @override
  State<_StoreCategoryManagementPage> createState() =>
      _StoreCategoryManagementPageState();
}

class _StoreCategoryManagementPageState
    extends State<_StoreCategoryManagementPage> {
  late List<StoreCategory> _categories = List.of(widget.categories);
  String? _workingCategoryId;
  bool _refreshing = false;
  bool _reordering = false;

  Future<void> _reloadCategories() async {
    setState(() => _refreshing = true);
    try {
      final categories = await widget.loadCategories();
      if (mounted) setState(() => _categories = categories);
    } catch (error) {
      if (mounted) _showMessage(widget.errorMessage(error));
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _editCategory([StoreCategory? category]) async {
    if (_workingCategoryId != null) return;
    setState(() => _workingCategoryId = category?.id ?? 'new');
    try {
      if (await widget.editCategory(category, _categories)) {
        await _reloadCategories();
      }
    } catch (error) {
      if (mounted) _showMessage(widget.errorMessage(error));
    } finally {
      if (mounted) setState(() => _workingCategoryId = null);
    }
  }

  Future<void> _reorderCategories(int oldIndex, int newIndex) async {
    if (_reordering ||
        _refreshing ||
        _workingCategoryId != null ||
        oldIndex == newIndex) {
      return;
    }
    final previousOrder = _categories;
    final reorderedCategories = List<StoreCategory>.of(_categories);
    final movedCategory = reorderedCategories.removeAt(oldIndex);
    reorderedCategories.insert(newIndex, movedCategory);
    final categoriesWithUpdatedPositions = List<StoreCategory>.generate(
      reorderedCategories.length,
      (index) => reorderedCategories[index].copyWith(order: index),
      growable: false,
    );
    setState(() {
      _categories = categoriesWithUpdatedPositions;
      _reordering = true;
    });
    try {
      await widget.reorderCategories(
        categoriesWithUpdatedPositions
            .map((category) => category.id)
            .toList(growable: false),
      );
    } catch (error) {
      if (mounted) {
        setState(() => _categories = previousOrder);
        _showMessage(widget.errorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  Future<void> _toggleCategoryActive(StoreCategory category) async {
    await _runCategoryAction(
      category,
      () => widget.toggleCategoryActive(category),
    );
  }

  Future<void> _confirmDelete(StoreCategory category) async {
    final productDescription = category.productCount == 1
        ? '1 produto continuará na loja, mas ficará sem categoria.'
        : '${category.productCount} produtos continuarão na loja, mas ficarão sem categoria.';
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir categoria?'),
        content: Text(
          category.productCount > 0
              ? 'A categoria ficará inativa. $productDescription '
                    'Você poderá ativá-la novamente depois.'
              : 'A categoria ficará inativa. Você poderá ativá-la novamente depois.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Excluir categoria'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _runCategoryAction(category, () => widget.deleteCategory(category));
  }

  Future<void> _runCategoryAction(
    StoreCategory category,
    Future<bool> Function() action,
  ) async {
    if (_workingCategoryId != null) return;
    setState(() => _workingCategoryId = category.id);
    try {
      if (await action()) await _reloadCategories();
    } catch (error) {
      if (mounted) _showMessage(widget.errorMessage(error));
    } finally {
      if (mounted) setState(() => _workingCategoryId = null);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String? _categoryImageUrl(StoreCategory category) {
    final categoryImage = category.imageUrl?.trim();
    if (categoryImage != null && categoryImage.isNotEmpty) {
      return categoryImage;
    }
    for (final product in widget.products) {
      final sameCategory =
          product.categoryId == category.id ||
          product.category?.trim().toLowerCase() ==
              category.name.trim().toLowerCase();
      final productImage = product.imageUrl?.trim();
      if (sameCategory && productImage != null && productImage.isNotEmpty) {
        return productImage;
      }
    }
    return null;
  }

  StoreCategoryImage? _fallbackImage(StoreCategory category) {
    final storeType = widget.storeType.trim().toLowerCase();
    final storeImageCategory = switch (storeType) {
      'food' || 'restaurant' => 'Restaurante',
      _ => widget.storeType,
    };
    return StoreCategoryImages.forCategory(category.name) ??
        StoreCategoryImages.forCategory(storeImageCategory);
  }

  Widget _categoryImage(StoreCategory category) {
    final imageUrl = _categoryImageUrl(category);
    if (imageUrl != null) {
      return OptimizedNetworkImage.network(
        imageUrl,
        key: ValueKey('manage-category-image-${category.id}'),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _categoryImagePlaceholder(),
      );
    }
    final fallback = _fallbackImage(category);
    if (fallback == null) return _categoryImagePlaceholder();
    return StoreCategoryPhoto(
      key: ValueKey('manage-category-image-${category.id}'),
      image: fallback,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _categoryImagePlaceholder(),
    );
  }

  Widget _categoryImagePlaceholder() => ColoredBox(
    color: BrandColors.primaryContainer,
    child: const Center(
      child: Icon(Icons.category_outlined, color: BrandColors.primary),
    ),
  );

  Widget _categoryCard(StoreCategory category, int index) {
    final busy = _workingCategoryId != null || _reordering || _refreshing;
    return ReorderableDelayedDragStartListener(
      key: ValueKey('manage-category-${category.id}'),
      index: index,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppAppearance.spacing8),
        child: Card(
          margin: EdgeInsets.zero,
          color: AppAppearance.surface,
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                  child: SizedBox(
                    width: AppAppearance.layoutSize68,
                    height: AppAppearance.layoutSize68,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _categoryImage(category),
                        ReorderableDragStartListener(
                          key: ValueKey(
                            'manage-category-reorder-${category.id}',
                          ),
                          index: index,
                          child: Align(
                            alignment: Alignment.bottomRight,
                            child: Container(
                              width: AppAppearance.layoutSize32,
                              height: AppAppearance.layoutSize32,
                              decoration: BoxDecoration(
                                color: AppAppearance.surface.withValues(
                                  alpha: 0.9,
                                ),
                                borderRadius: BorderRadius.only(
                                  topLeft: Radius.circular(
                                    AppAppearance.radiusInput,
                                  ),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Semantics(
                                label:
                                    'Arraste ${category.name} para mudar a ordem',
                                child: const Icon(
                                  Icons.drag_indicator,
                                  color: BrandColors.muted,
                                  size: AppAppearance.layoutSize20,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        category.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: BrandColors.ink,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.spacing4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${category.active ? 'Ativa' : 'Inativa'} · '
                              '${category.productCount} '
                              '${category.productCount == 1 ? 'produto' : 'produtos'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: BrandColors.muted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('manage-category-edit-${category.id}'),
                  tooltip: 'Editar ${category.name}',
                  onPressed: busy ? null : () => _editCategory(category),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  key: ValueKey('manage-category-toggle-${category.id}'),
                  tooltip: category.active
                      ? 'Desativar ${category.name}'
                      : 'Ativar ${category.name}',
                  onPressed: busy
                      ? null
                      : () => _toggleCategoryActive(category),
                  icon: Icon(
                    category.active
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
                IconButton(
                  key: ValueKey('manage-category-delete-${category.id}'),
                  tooltip: 'Excluir ${category.name}',
                  onPressed: busy ? null : () => _confirmDelete(category),
                  color: BrandColors.error,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.category_outlined,
            size: AppAppearance.layoutSize48,
            color: BrandColors.muted,
          ),
          const SizedBox(height: AppAppearance.spacing12),
          const Text('Nenhuma categoria cadastrada.'),
          const SizedBox(height: AppAppearance.spacing8),
          FilledButton.icon(
            onPressed:
                _workingCategoryId == null && !_reordering && !_refreshing
                ? () => _editCategory()
                : null,
            icon: const Icon(Icons.add),
            label: const Text('Adicionar categoria'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(
      backgroundColor: AppAppearance.surface,
      foregroundColor: BrandColors.ink,
      title: const Text('Gerenciar categorias'),
      actions: [
        IconButton(
          tooltip: 'Adicionar categoria',
          onPressed: _workingCategoryId == null && !_reordering && !_refreshing
              ? () => _editCategory()
              : null,
          icon: const Icon(Icons.add),
        ),
      ],
    ),
    body: Column(
      children: [
        if (_refreshing) const LinearProgressIndicator(),
        if (_categories.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing8,
              AppAppearance.spacing16,
              0,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.drag_indicator,
                  color: BrandColors.muted,
                  size: AppAppearance.layoutSize20,
                ),
                const SizedBox(width: AppAppearance.spacing8),
                Expanded(
                  child: Text(
                    _reordering
                        ? 'Salvando a nova ordem...'
                        : 'Segure uma categoria e arraste para mudar a ordem.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: BrandColors.muted),
                  ),
                ),
                if (_reordering)
                  const SizedBox(
                    width: AppAppearance.layoutSize20,
                    height: AppAppearance.layoutSize20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _categories.isEmpty
              ? _emptyState()
              : RefreshIndicator(
                  onRefresh: _reloadCategories,
                  child: IgnorePointer(
                    ignoring:
                        _reordering ||
                        _refreshing ||
                        _workingCategoryId != null,
                    child: ReorderableListView.builder(
                      key: const ValueKey('manage-category-list'),
                      padding: const EdgeInsets.all(AppAppearance.spacing12),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _categories.length,
                      buildDefaultDragHandles: false,
                      onReorderItem: _reorderCategories,
                      itemBuilder: (_, index) =>
                          _categoryCard(_categories[index], index),
                    ),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _StoreCategoryEditorPage extends StatefulWidget {
  const _StoreCategoryEditorPage({
    required this.category,
    required this.categories,
    required this.storeType,
  });

  final StoreCategory? category;
  final List<StoreCategory> categories;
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
  Color get _surface =>
      _isAndroidDashboard ? BrandColors.surface : AppAppearance.background;
  Color get _brandContainer => _isAndroidDashboard
      ? BrandColors.primary.withValues(alpha: 0.1)
      : _legacyBrandContainer;

  final _picker = ImagePicker();
  final _imageSearch = TextEditingController();
  late final TextEditingController _name;
  List<DishIllustrationImage> _images = const [];
  DishIllustrationImage? _selectedIllustration;
  List<String?>? _orderedCategoryIds;
  late int _position;
  Uint8List? _localImageBytes;
  String? _localImageContentType;
  String? _existingImageUrl;
  bool _searching = false;
  bool _hasSearched = false;
  bool _pickingImage = false;
  bool _imageChanged = false;
  bool _removeImage = false;
  late bool _active;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category?.name ?? '');
    final categories = _categoriesInOrder();
    final currentIndex = categories.indexWhere(
      (category) => category.id == widget.category?.id,
    );
    _position = widget.category == null
        ? categories.length
        : currentIndex >= 0
        ? currentIndex
        : widget.category!.order;
    _imageSearch.text = widget.category?.name ?? '';
    _existingImageUrl = widget.category?.imageUrl;
    _active = widget.category?.active ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _imageSearch.dispose();
    super.dispose();
  }

  List<StoreCategory> _categoriesInOrder() {
    final categories = List<StoreCategory>.of(widget.categories);
    categories.sort((left, right) {
      final byOrder = left.order.compareTo(right.order);
      if (byOrder != 0) return byOrder;
      final byName = left.name.toLowerCase().compareTo(
        right.name.toLowerCase(),
      );
      return byName != 0 ? byName : left.id.compareTo(right.id);
    });
    return categories;
  }

  Future<void> _reorderCategories() async {
    final categories = _categoriesInOrder();
    final categoriesById = {
      for (final category in categories) category.id: category,
    };
    final categoryIds = List<String?>.of(
      _orderedCategoryIds ??
          categories.map<String?>((category) => category.id).toList(),
    );
    if (widget.category == null && !categoryIds.contains(null)) {
      categoryIds.insert(_position.clamp(0, categoryIds.length).toInt(), null);
    } else if (widget.category != null &&
        !categoryIds.contains(widget.category!.id)) {
      categoryIds.insert(
        _position.clamp(0, categoryIds.length).toInt(),
        widget.category!.id,
      );
    }
    final entries = categoryIds
        .map((id) {
          if (id == null) {
            final name = _name.text.trim();
            return _CategoryOrderEntry(
              categoryId: null,
              name: name.isEmpty ? 'Nova categoria' : name,
              isBeingEdited: true,
            );
          }
          final category = categoriesById[id];
          return _CategoryOrderEntry(
            categoryId: id,
            name: id == widget.category?.id && _name.text.trim().isNotEmpty
                ? _name.text.trim()
                : category?.name ?? id,
            isBeingEdited: id == widget.category?.id,
            active: category?.active ?? true,
          );
        })
        .toList(growable: true);
    final result = await Navigator.of(context).push<_CategoryOrderResult>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: Theme.of(context),
          child: _StoreCategoryReorderPage(entries: entries),
        ),
      ),
    );
    if (!mounted || result == null) return;
    final editedId = widget.category?.id;
    final editedPosition = result.categoryIds.indexOf(editedId);
    if (editedPosition < 0) return;
    setState(() {
      _orderedCategoryIds = result.categoryIds;
      _position = editedPosition;
    });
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

  Future<void> _pickLocalImage(MediaSource source) async {
    if (_pickingImage) return;
    setState(() => _pickingImage = true);
    try {
      final file = source == MediaSource.camera
          ? await InAppCameraPage.capture(
              context,
              allowedModes: const {CameraCaptureMode.photo},
              imageQuality: 82,
              maxWidth: 1280,
              maxHeight: 1280,
            )
          : await _picker.pickImage(
              source: ImageSource.gallery,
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
    if (image.pageId == null) {
      setState(
        () => _searchError =
            'Não foi possível registrar a origem desta imagem. Faça outra busca.',
      );
      return;
    }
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
    final orderedCategoryIds = _orderedCategoryIds;
    final order = orderedCategoryIds == null
        ? _position
        : orderedCategoryIds.indexOf(widget.category?.id);
    if (name.isEmpty ||
        name.length > 80 ||
        order < 0 ||
        (_selectedIllustration != null &&
            _selectedIllustration!.pageId == null)) {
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
      'active': _active,
    };
    if (_imageChanged && _removeImage) {
      values.addAll({
        'imageUrl': null,
        'imageCredit': null,
        'imageLicense': null,
        'imageLicenseUrl': null,
        'imageSourceUrl': null,
      });
    }
    final imageBytes = _localImageBytes;
    final imageType = _localImageContentType;
    Navigator.of(context).pop(
      _StoreCategoryEditResult(
        values: values,
        image: imageBytes == null || imageType == null
            ? null
            : _CategoryLocalImage(bytes: imageBytes, contentType: imageType),
        commonsImagePageId: _selectedIllustration?.pageId,
        orderedCategoryIds: orderedCategoryIds,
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
            : OptimizedNetworkImage.network(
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
              : () => _pickLocalImage(MediaSource.gallery),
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
              : () => _pickLocalImage(MediaSource.camera),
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
                    child: OptimizedNetworkImage.network(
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

  Widget _editorSection({
    required String title,
    required String description,
    required List<Widget> children,
  }) => Card(
    margin: EdgeInsets.zero,
    color: _surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
      side: BorderSide(color: _border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: _ink,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing4),
          Text(
            description,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: _muted),
          ),
          const SizedBox(height: AppAppearance.spacing16),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final title = widget.category == null
        ? 'Nova categoria'
        : 'Editar categoria';
    return Scaffold(
      backgroundColor: _canvas,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: _ink,
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: _ink,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back_rounded),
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
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing16),
              child: Text(
                widget.category == null
                    ? 'Organize como os clientes encontrarão seus itens.'
                    : 'Atualize como os clientes veem esta categoria.',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: _muted),
              ),
            ),
            _editorSection(
              title: 'Detalhes da categoria',
              description: 'Defina o nome, a ordem e a visibilidade.',
              children: [
                TextField(
                  controller: _name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nome da categoria',
                  ),
                ),
                const SizedBox(height: AppAppearance.spacing12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Posição na loja',
                            style: Theme.of(
                              context,
                            ).textTheme.labelLarge?.copyWith(color: _muted),
                          ),
                          const SizedBox(height: AppAppearance.spacing4),
                          Text(
                            '${_position + 1} de ${widget.categories.length + (widget.category == null ? 1 : 0)} categorias',
                            style: Theme.of(
                              context,
                            ).textTheme.bodyMedium?.copyWith(color: _ink),
                          ),
                        ],
                      ),
                    ),
                    Semantics(
                      key: const ValueKey('category-editor-position'),
                      button: true,
                      label:
                          'Posição ${_position + 1}. Toque para reordenar categorias.',
                      child: InkWell(
                        onTap: _reorderCategories,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusInput,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: AppAppearance.layoutSize48,
                            minHeight: AppAppearance.layoutSize48,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _brandContainer,
                            border: Border.all(color: _brand),
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusInput,
                            ),
                          ),
                          child: Text(
                            '${_position + 1}',
                            style: TextStyle(
                              color: _brand,
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppAppearance.spacing8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('category-reorder-button'),
                    onPressed: _reorderCategories,
                    icon: const Icon(Icons.reorder),
                    label: const Text('Reordenar categorias'),
                    style: AppAppearance.outlinedButtonStyle(
                      foregroundColor: _brand,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize48,
                      ),
                    ),
                  ),
                ),
                if (widget.category != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Categoria visível na loja'),
                    subtitle: Text(
                      _active
                          ? 'Os clientes podem encontrar esta categoria.'
                          : 'A categoria fica oculta; os produtos são preservados.',
                    ),
                    value: _active,
                    onChanged: (value) => setState(() => _active = value),
                  ),
              ],
            ),
            const SizedBox(height: AppAppearance.spacing12),
            _editorSection(
              title: 'Imagem da categoria',
              description: 'Escolha uma imagem que represente esta categoria.',
              children: [
                _selectedImagePreview(),
                if (_selectedIllustration != null) ...[
                  const SizedBox(height: AppAppearance.spacing8),
                  Text(
                    'Crédito: ${_selectedIllustration!.artist} · '
                    '${_selectedIllustration!.license}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: _muted),
                  ),
                ],
                if (_pickingImage) ...[
                  const SizedBox(height: AppAppearance.spacing10),
                  LinearProgressIndicator(color: _brand),
                ],
                const SizedBox(height: AppAppearance.spacing12),
                _imageSourceButtons(),
                if (_selectedIllustration != null ||
                    _localImageBytes != null ||
                    _existingImageUrl != null) ...[
                  const SizedBox(height: AppAppearance.spacing4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _clearImage,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remover imagem'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppAppearance.spacing12),
            _editorSection(
              title: 'Banco de imagens',
              description:
                  'Busque no Wikimedia Commons imagens com licença '
                  'reutilizável e dados de autoria.',
              children: [
                Wrap(
                  spacing: AppAppearance.spacing8,
                  runSpacing: AppAppearance.spacing4,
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
                const SizedBox(height: AppAppearance.spacing12),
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
                        ),
                      ),
                    ),
                    const SizedBox(width: AppAppearance.spacing8),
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
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: AppPageContent(
          child: Container(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing10,
              AppAppearance.spacing16,
              AppAppearance.spacing12,
            ),
            decoration: BoxDecoration(
              color: _surface,
              border: Border(top: BorderSide(color: _border)),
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
      ),
    );
  }
}
