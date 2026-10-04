import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _filter = 'all';
  String _screenTitle = 'Notificações';
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = context.read<AuthProvider>().token;
    try {
      final r = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/notifications'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      );
      if (r.statusCode == 200) {
        _items = (jsonDecode(r.body) as List).cast<Map<String, dynamic>>();
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _readAll() async {
    final token = context.read<AuthProvider>().token;
    await http.patch(
      Uri.parse('${ApiConfig.baseUrl}/notifications/read-all'),
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
    );
    if (mounted) {
      setState(() {
        for (final item in _items) {
          item['readAt'] = DateTime.now().toIso8601String();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items
        .where(
          (i) =>
              _filter == 'all' ||
              (_filter == 'ride'
                  ? (i['type']?.toString().contains('RIDE') == true ||
                        i['type'] == 'DISPATCH')
                  : !(i['type']?.toString().contains('RIDE') == true ||
                        i['type'] == 'DISPATCH')),
        )
        .toList();
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        actions: [
          IconButton(
            onPressed: _readAll,
            icon: const Icon(Icons.check_rounded),
          ),
        ],
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_notifications',
        tokenProvider: () => context.read<AuthProvider>().token,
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
              setState(() => _filter = nextFilter);
            }
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: Column(
          children: [
            _FilterBar(
              filter: _filter,
              onFilter: (v) => setState(() => _filter = v),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                  ? const Center(child: Text('Nenhuma notificação ainda'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                      itemCount: visible.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _NotificationTile(item: visible[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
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
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    child: Row(
      children: ['all', 'ride', 'system']
          .map(
            (v) => Padding(
              padding: const EdgeInsets.only(right: 8),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: active ? BrandColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active ? BrandColors.primary : const Color(0xFFE8ECF4),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : BrandColors.ink,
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: unread
              ? BrandColors.primary.withValues(alpha: .2)
              : const Color(0xFFE8ECF4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: BrandColors.primary.withValues(alpha: .12),
            child: Icon(
              isMoto ? Icons.two_wheeler_rounded : Icons.directions_car_rounded,
              color: BrandColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title']?.toString() ?? 'Atualização',
                  style: TextStyle(
                    fontWeight: unread ? FontWeight.w900 : FontWeight.w700,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item['body']?.toString() ?? '',
                  style: const TextStyle(
                    fontSize: 12,
                    color: BrandColors.muted,
                    height: 1.35,
                  ),
                ),
                if (details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      details,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (amount != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Valor da corrida: R\$ ${double.tryParse(amount.toString())?.toStringAsFixed(2) ?? amount}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: BrandColors.primary,
                      ),
                    ),
                  ),
                const SizedBox(height: 5),
                Text(
                  item['createdAt']?.toString() ?? '',
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
