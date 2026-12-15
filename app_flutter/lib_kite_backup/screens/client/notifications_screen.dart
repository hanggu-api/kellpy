import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_appearance.dart';
import '../../theme/brand_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/infinite_pagination.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/app_ui/app_status_view.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.bottomNavigationBar});

  final Widget? bottomNavigationBar;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _filter = 'all';
  String _screenTitle = 'Notificações';
  bool _loading = true;
  bool _readingAll = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  final _scrollController = ScrollController();
  final InfiniteListWindow _itemWindow = InfiniteListWindow();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_revealMore);
    _load();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_revealMore)
      ..dispose();
    super.dispose();
  }

  void _revealMore() {
    if (!_scrollController.hasClients ||
        _scrollController.position.extentAfter > 300) {
      return;
    }
    if (_itemWindow.revealNext(_visibleItems.length)) setState(() {});
  }

  List<Map<String, dynamic>> get _visibleItems => _items
      .where(
        (item) =>
            _filter == 'all' ||
            (_filter == 'ride'
                ? (item['type']?.toString().contains('RIDE') == true ||
                      item['type'] == 'DISPATCH')
                : !(item['type']?.toString().contains('RIDE') == true ||
                      item['type'] == 'DISPATCH')),
      )
      .toList();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<AuthProvider>().token;
    try {
      final r = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/notifications'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      );
      if (r.statusCode == 200) {
        final decoded = jsonDecode(r.body);
        if (decoded is! List) {
          throw const FormatException('Resposta de notificações inválida.');
        }
        _items = decoded.map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Notificação inválida na resposta.');
          }
          return Map<String, dynamic>.from(item);
        }).toList();
        _itemWindow.reset();
      } else {
        throw Exception(
          r.statusCode == 401
              ? 'Sua sessão expirou. Entre novamente.'
              : 'Não foi possível carregar as notificações.',
        );
      }
    } catch (error, stack) {
      AppLogger.error(
        'NotificationsScreen',
        'Não foi possível carregar notificações.',
        error: error,
        stack: stack,
      );
      if (mounted) setState(() => _error = error.toString());
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _readAll() async {
    if (_readingAll) return;
    setState(() => _readingAll = true);
    final token = context.read<AuthProvider>().token;
    try {
      final response = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/notifications/read-all'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          response.statusCode == 401
              ? 'Sua sessão expirou. Entre novamente.'
              : 'Não foi possível marcar as notificações como lidas.',
        );
      }
      if (mounted) {
        setState(() {
          for (final item in _items) {
            item['readAt'] = DateTime.now().toIso8601String();
          }
        });
      }
    } catch (error, stack) {
      AppLogger.error(
        'NotificationsScreen',
        'Não foi possível marcar as notificações como lidas.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _readingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isProvider = context.read<AuthProvider>().isProvider;
    final visible = _visibleItems;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        actions: [
          IconButton(
            onPressed: _readingAll ? null : _readAll,
            icon: _readingAll
                ? const SizedBox(
                    width: AppAppearance.layoutSize20,
                    height: AppAppearance.layoutSize20,
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2,
                    ),
                  )
                : const Icon(Icons.check_rounded),
          ),
        ],
      ),
      body: ScreenLayoutBody(
        screenKey: isProvider
            ? 'provider_notifications'
            : 'client_notifications',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 5),
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'notifications.read_all': (_) => _readAll(),
          'notifications.filter': (values) async {
            final nextFilter = values['filter']?.toString();
            if (nextFilter != null &&
                ['all', 'ride', 'system'].contains(nextFilter) &&
                mounted) {
              setState(() {
                _filter = nextFilter;
                _itemWindow.reset();
              });
            }
          },
          isProvider ? 'navigation.provider.home' : 'navigation.client.home':
              (_) async =>
                  context.go(isProvider ? '/provider/home' : '/client/home'),
        },
        child: Column(
          children: [
            _FilterBar(
              filter: _filter,
              onFilter: (v) => setState(() {
                _filter = v;
                _itemWindow.reset();
              }),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: ClientListCardSkeletonList(itemCount: 5),
                    )
                  : _error != null
                  ? AppStatusView(
                      icon: Icons.cloud_off_rounded,
                      message: _error!,
                      actionLabel: 'Tentar novamente',
                      onAction: _load,
                    )
                  : visible.isEmpty
                  ? const Center(child: Text('Nenhuma notificação ainda'))
                  : ListView.builder(
                      controller: _scrollController,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        AppAppearance.pageGutter(context),
                        AppAppearance.spacing12,
                        AppAppearance.pageGutter(context),
                        AppAppearance.spacing32,
                      ),
                      itemCount: _itemWindow.countFor(visible.length),
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppAppearance.spacing10,
                        ),
                        child: _NotificationTile(item: visible[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: widget.bottomNavigationBar,
    );
  }
}

class _FilterBar extends StatelessWidget {
  final String filter;
  final ValueChanged<String> onFilter;
  const _FilterBar({required this.filter, required this.onFilter});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.symmetric(
      horizontal: AppAppearance.pageGutter(context),
      vertical: AppAppearance.spacing10,
    ),
    child: Row(
      children: ['all', 'ride', 'system']
          .map(
            (v) => Padding(
              padding: const EdgeInsets.only(right: AppAppearance.spacing8),
              child: _FilterChip(
                label: v == 'all'
                    ? 'Todas'
                    : v == 'ride'
                    ? 'Viagens'
                    : 'Sistema',
                active: filter == v,
                onTap: () => onFilter(v),
              ),
            ),
          )
          .toList(),
    ),
  );
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing14,
        vertical: AppAppearance.spacing8,
      ),
      decoration: BoxDecoration(
        color: active ? BrandColors.primary : AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        border: Border.all(
          color: active ? BrandColors.primary : AppAppearance.borderSoft,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppAppearance.fontSizeCaption,
          fontWeight: AppAppearance.fontWeightBold,
          color: active ? AppAppearance.paletteWhite : BrandColors.ink,
        ),
      ),
    ),
  );
}

class _NotificationTile extends StatelessWidget {
  final Map<String, dynamic> item;
  const _NotificationTile({required this.item});
  @override
  Widget build(BuildContext context) {
    final unread = item['readAt'] == null;
    final isMoto = item['vehicleType']?.toString().toLowerCase() == 'moto';
    final amount = item['amount'];
    final details = [
      item['vehicleModel'],
      item['vehicleColor'],
      item['vehiclePlate'],
    ].where((v) => v != null && v.toString().isNotEmpty).join(' • ');
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing14),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: unread
              ? BrandColors.primary.withValues(alpha: .2)
              : AppAppearance.borderSoft,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              isMoto ? Icons.two_wheeler_rounded : Icons.directions_car_rounded,
              color: BrandColors.primary,
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title']?.toString() ?? 'Atualização',
                  style: TextStyle(
                    fontWeight: unread
                        ? AppAppearance.fontWeightBlack
                        : AppAppearance.fontWeightBold,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                Text(
                  item['body']?.toString() ?? '',
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaption,
                    color: BrandColors.muted,
                    height: AppAppearance.layoutSize1_35,
                  ),
                ),
                if (details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppAppearance.spacing8),
                    child: Text(
                      details,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeCaption,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                if (amount != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppAppearance.spacing6),
                    child: Text(
                      'Valor da corrida: R\$ ${double.tryParse(amount.toString())?.toStringAsFixed(2) ?? amount}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeCaption,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        color: BrandColors.primary,
                      ),
                    ),
                  ),
                const SizedBox(height: AppAppearance.layoutSize5),
                Text(
                  item['createdAt']?.toString() ?? '',
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeMicro,
                    color: AppAppearance.paletteGrey,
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
