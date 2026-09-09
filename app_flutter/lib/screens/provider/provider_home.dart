import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/ws_service.dart';
import '../../theme/brand_theme.dart';

class ProviderHomeScreen extends StatefulWidget {
  const ProviderHomeScreen({super.key});

  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen> {
  WsService? _ws;
  bool _available = false;
  bool _updatingAvailability = false;
  Timer? _offersTimer;
  Timer? _locationTimer;
  late final LocationProvider _location;
  bool _locationUpdating = false;
  String? _locationLabel;
  bool _offersLoading = false;
  List<Map<String, dynamic>> _offers = [];

  @override
  void initState() {
    super.initState();
    _location = LocationProvider(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _initWs());
    _offersTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _loadOffers(),
    );
    _locationTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _publishCurrentLocation(),
    );
  }

  void _initWs() {
    final auth = context.read<AuthProvider>();
    _ws = WsService(tokenProvider: () => auth.token);
    _ws!.connect();
    _ws!.listen('service:dispatch', (data) {
      _loadOffers();
      if (!mounted) return;
      final title = data['title'] ?? 'Nova solicitacao';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nova solicitacao: $title'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: BrandColors.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _ws?.dispose();
    _offersTimer?.cancel();
    _locationTimer?.cancel();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _buildHeader(auth)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 112),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _buildAvailabilityCard(),
                  const SizedBox(height: 16),
                  _buildOffersCard(),
                  const SizedBox(height: 16),
                  _buildOverviewCard(),
                  const SizedBox(height: 16),
                  _buildRadarCard(),
                  const SizedBox(height: 16),
                  _buildQuickActions(),
                ]),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildHeader(AuthProvider auth) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          const BrandMark(compact: true),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'VELODIRETO',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: BrandColors.primary,
                  ),
                ),
                Text(
                  'Radar do prestador',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.ink,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Perfil',
            onPressed: () => context.push('/provider/profile'),
            icon: const Icon(
              Icons.person_outline_rounded,
              color: BrandColors.ink,
            ),
            style: IconButton.styleFrom(backgroundColor: BrandColors.surface),
          ),
          IconButton(
            tooltip: 'Sair',
            onPressed: auth.logout,
            icon: const Icon(Icons.logout_rounded, color: BrandColors.ink),
            style: IconButton.styleFrom(backgroundColor: BrandColors.surface),
          ),
        ],
      ),
    );
  }

  Widget _buildAvailabilityCard() {
    final statusColor = _available ? Colors.green : BrandColors.secondary;
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor.withValues(alpha: 0.14),
            ),
            child: Icon(Icons.radar_rounded, color: statusColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _available ? 'Radar ativo' : 'Radar pausado',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: BrandColors.secondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _available
                      ? 'Recebendo novas chamadas'
                      : 'Fique online para trabalhar',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: BrandColors.ink,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _available,
            activeThumbColor: BrandColors.secondary,
            onChanged: _updatingAvailability ? null : _setAvailability,
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewCard() {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'SEU PAINEL DE HOJE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: BrandColors.muted,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: BrandColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: BrandColors.accent,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Pix direto',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: BrandColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Pronto para receber',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: BrandColors.ink,
              letterSpacing: -1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _available
                ? 'As novas oportunidades aparecerao aqui.'
                : 'Ative o radar para comecar a receber oportunidades.',
            style: const TextStyle(
              fontSize: 14,
              height: 1.4,
              color: BrandColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOffersCard() {
    if (_offersLoading && _offers.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final pending = _offers
        .where((offer) => offer['status'] == 'PENDING')
        .toList();
    final active = _offers
        .where(
          (offer) => [
            'ACCEPTED',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains((offer['service'] as Map?)?['status']),
        )
        .toList();
    final awaitingPayment = _offers
        .where(
          (offer) =>
              (offer['service'] as Map?)?['status'] == 'COMPLETED' &&
              (offer['service'] as Map?)?['paymentStatus'] != 'PAID',
        )
        .toList();
    if (pending.isEmpty && active.isEmpty && awaitingPayment.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'NOVAS SOLICITAÇÕES',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(height: 8),
        ...active.map(_buildActiveTripCard),
        ...awaitingPayment.map(_buildActiveTripCard),
        ...pending.map(_buildOfferCard),
      ],
    );
  }

  Widget _buildActiveTripCard(Map<String, dynamic> offer) {
    final service = (offer['service'] as Map?)?.cast<String, dynamic>() ?? {};
    final status = service['status'] as String? ?? 'ACCEPTED';
    final action = switch (status) {
      'ACCEPTED' => ('Cheguei na origem', 'ARRIVED', Icons.flag_rounded),
      'ARRIVED' => ('Iniciar viagem', 'IN_PROGRESS', Icons.play_arrow_rounded),
      'IN_PROGRESS' => ('Finalizar viagem', 'COMPLETED', Icons.check_rounded),
      _ => ('Atualizar viagem', null, Icons.sync_rounded),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.route_rounded, color: BrandColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _tripStatusLabel(status),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  'R\$ ${((offer['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(2).replaceAll('.', ',')}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: BrandColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _offerAddress(Icons.radio_button_checked, service['originAddress']),
            const SizedBox(height: 8),
            _offerAddress(Icons.location_on_rounded, service['destAddress']),
            if (action.$2 != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () =>
                      _updateTripStatus(service['id'] as String, action.$2!),
                  icon: Icon(action.$3),
                  label: Text(action.$1),
                ),
              ),
            ],
            if (status == 'COMPLETED')
              if (service['paymentStatus'] == 'PAID')
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Pagamento em dinheiro: recebido',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF168A55),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _confirmCashPayment(service['id'] as String),
                      icon: const Icon(Icons.payments_rounded),
                      label: const Text('Confirmar recebimento em dinheiro'),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  String _tripStatusLabel(String status) => switch (status) {
    'ACCEPTED' => 'A caminho da origem',
    'ARRIVED' => 'Aguardando passageiro',
    'IN_PROGRESS' => 'Viagem em andamento',
    'COMPLETED' => 'Viagem concluída',
    _ => 'Corrida ativa',
  };

  Widget _buildOfferCard(Map<String, dynamic> offer) {
    final service = (offer['service'] as Map?)?.cast<String, dynamic>() ?? {};
    final price = (offer['price'] as num?)?.toDouble();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.notifications_active_rounded,
                  color: BrandColors.accent,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Solicitação de viagem',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                if (price != null)
                  Text(
                    'R\$ ${price.toStringAsFixed(2).replaceAll('.', ',')}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: BrandColors.primary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _offerAddress(Icons.radio_button_checked, service['originAddress']),
            const SizedBox(height: 8),
            _offerAddress(Icons.location_on_rounded, service['destAddress']),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _acceptOffer(offer['offerId'] as String),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Aceitar viagem'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _offerAddress(IconData icon, dynamic value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: BrandColors.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          value as String? ?? 'Endereço não informado',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: BrandColors.ink),
        ),
      ),
    ],
  );

  Future<void> _loadOffers() async {
    if (!mounted || _offersLoading) return;
    final auth = context.read<AuthProvider>();
    setState(() => _offersLoading = true);
    try {
      final response = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/providers/active-requests'),
        headers: {'Authorization': 'Bearer ${auth.token}'},
      );
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(response.body) as List;
      if (mounted) {
        setState(() {
          _offers = decoded
              .cast<Map>()
              .map((item) => item.cast<String, dynamic>())
              .toList();
        });
      }
    } catch (_) {
      // O WebSocket continua sendo a notificacao imediata; o polling recupera.
    } finally {
      if (mounted) setState(() => _offersLoading = false);
    }
  }

  Future<void> _acceptOffer(String offerId) async {
    final auth = context.read<AuthProvider>();
    try {
      final response = await http.post(
        Uri.parse(
          '${ApiConfig.baseUrl}/services/offers/$offerId/accept-provider',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${auth.token}',
        },
      );
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        throw Exception(body['error'] ?? 'Não foi possível aceitar a viagem');
      }
      await _loadOffers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Viagem aceita. Passageiro notificado.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _updateTripStatus(String serviceId, String status) async {
    final auth = context.read<AuthProvider>();
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/status'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${auth.token}',
        },
        body: jsonEncode({'status': status}),
      );
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        throw Exception(body['error'] ?? 'Não foi possível atualizar a viagem');
      }
      await _loadOffers();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _confirmCashPayment(String serviceId) async {
    final auth = context.read<AuthProvider>();
    try {
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/payment'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${auth.token}',
        },
        body: jsonEncode({'method': 'CASH'}),
      );
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        throw Exception(
          body['error'] ?? 'Não foi possível confirmar o pagamento',
        );
      }
      await _loadOffers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pagamento confirmado com sucesso.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Widget _buildRadarCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: 190,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _RadarPainter(active: _available)),
            ),
            Positioned(
              top: 14,
              left: 14,
              child: _pill(
                Icons.location_on_outlined,
                _available
                    ? (_locationLabel == null ? 'GPS aguardando' : 'GPS ativo')
                    : 'Localizacao pausada',
              ),
            ),
            Positioned(
              bottom: 14,
              right: 14,
              child: _pill(Icons.near_me_rounded, 'Atualizar local'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: BrandColors.ink),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: BrandColors.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    return Row(
      children: [
        Expanded(
          child: _actionCard(
            Icons.my_location_rounded,
            'Atualizar\nlocalizacao',
            _updateLocation,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _actionCard(
            Icons.manage_accounts_rounded,
            'Editar\nperfil',
            () => context.push('/provider/profile'),
          ),
        ),
      ],
    );
  }

  Widget _actionCard(IconData icon, String label, VoidCallback action) {
    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: BrandColors.surfaceHigh),
        ),
        child: Row(
          children: [
            Icon(icon, color: BrandColors.primary, size: 23),
            const SizedBox(width: 10),
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w800,
                color: BrandColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(99),
          boxShadow: const [
            BoxShadow(
              color: Color(0x180B1C30),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _NavItem(icon: Icons.near_me_rounded, label: 'Radar', active: true),
            _NavItem(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Carteira',
            ),
            _NavItem(icon: Icons.history_rounded, label: 'Atividade'),
            _NavItem(icon: Icons.tune_rounded, label: 'Ajustes'),
          ],
        ),
      ),
    );
  }

  Future<void> _setAvailability(bool value) async {
    final auth = context.read<AuthProvider>();
    setState(() => _updatingAvailability = true);
    try {
      final response = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/providers/availability'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${auth.token}',
        },
        body: jsonEncode({'available': value}),
      );
      if (response.statusCode != 200) {
        throw Exception('Nao foi possivel atualizar disponibilidade');
      }
      if (mounted) setState(() => _available = value);
      if (value) await _publishCurrentLocation(showFeedback: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _updatingAvailability = false);
    }
  }

  Future<void> _updateLocation() async {
    await _publishCurrentLocation(showFeedback: true);
  }

  Future<void> _publishCurrentLocation({bool showFeedback = false}) async {
    if (_locationUpdating || (!_available && !showFeedback)) return;
    _locationUpdating = true;
    try {
      final position = await _location.getCurrentPosition();
      await _location.updateProviderLocation(
        lat: position.latitude,
        lng: position.longitude,
        heading: position.heading,
        speedKmh: position.speed * 3.6,
      );
      if (mounted) {
        setState(() {
          _locationLabel =
              '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}';
        });
        if (showFeedback) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Localização atualizada'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (error) {
      if (mounted && showFeedback) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      _locationUpdating = false;
    }
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? BrandColors.primary : BrandColors.muted;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 23),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({required this.active});

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final background = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFDCE9FF), Color(0xFFEFF4FF), Color(0xFFEADDFF)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(rect);
    canvas.drawRect(rect, background);

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 34) {
      canvas.drawLine(Offset(x, 0), Offset(x + 70, size.height), grid);
    }
    for (var y = 12.0; y < size.height; y += 30) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - 20), grid);
    }

    final route = Paint()
      ..color = active ? BrandColors.secondary : BrandColors.primary
      ..strokeWidth = 5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.72)
      ..cubicTo(
        size.width * 0.32,
        size.height * 0.14,
        size.width * 0.58,
        size.height * 0.94,
        size.width * 0.9,
        size.height * 0.28,
      );
    canvas.drawPath(path, route);

    canvas.drawCircle(
      Offset(size.width * 0.08, size.height * 0.72),
      7,
      Paint()..color = active ? BrandColors.secondary : BrandColors.primary,
    );
    canvas.drawCircle(
      Offset(size.width * 0.9, size.height * 0.28),
      8,
      Paint()..color = BrandColors.accent,
    );
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.active != active;
}
