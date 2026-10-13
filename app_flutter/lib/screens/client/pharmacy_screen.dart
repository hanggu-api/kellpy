import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/pharmacy_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

/// Tela "Remédios / Farmácias": busca o remédio, clica e vê as
/// farmácias de Imperatriz ordenadas por distância (haversine no backend).
class PharmacyScreen extends StatefulWidget {
  const PharmacyScreen({super.key});

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends State<PharmacyScreen> {
  final _searchCtrl = TextEditingController();
  late final PharmacyService _service;
  final LocationProvider _location = LocationProvider();

  List<Medicine> _medicines = const [];
  List<MedicineOffer> _offers = const [];
  List<Pharmacy> _nearby = const [];
  Medicine? _selected;
  bool _loading = false;
  String _screenTitle = 'Farmácias';
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _service = PharmacyService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final pos = await _location.getCurrentPosition();
      _lat = pos.latitude;
      _lng = pos.longitude;
    } catch (_) {
      _lat = -5.5266;
      _lng = -47.4777;
    }
    if (!mounted || _lat == null) return;
    setState(() => _loading = true);
    final nearby = await _service.nearby(lat: _lat!, lng: _lng!);
    if (!mounted) return;
    setState(() {
      _nearby = nearby;
      _loading = false;
    });
  }

  Future<void> _search(String q) async {
    if (q.trim().length < 2) {
      setState(() => _medicines = const []);
      return;
    }
    final results = await _service.searchMedicines(q);
    if (!mounted) return;
    setState(() => _medicines = results);
  }

  Future<void> _selectMedicine(Medicine med) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = med;
      _medicines = const [];
      _searchCtrl.text = med.name;
      _loading = true;
    });
    final offers = await _service.pharmaciesForMedicine(
      medicineId: med.id,
      lat: _lat ?? -5.5266,
      lng: _lng ?? -47.4777,
    );
    if (!mounted) return;
    setState(() {
      _offers = offers;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        backgroundColor: BrandColors.surface,
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_pharmacies',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        controllers: {'query': _searchCtrl},
        actions: {
          'pharmacy.search_medicine': (values) =>
              _search(values['query']?.toString() ?? _searchCtrl.text),
          'pharmacy.select_medicine': (values) async {
            final id = values['medicineId']?.toString();
            final medicine = _medicines
                .where((item) => item.id == id)
                .firstOrNull;
            if (medicine != null) await _selectMedicine(medicine);
          },
          'pharmacy.order_whatsapp': (values) async {
            final id = values['pharmacyId']?.toString();
            final pharmacy = [
              ..._nearby,
              ..._offers.map((offer) => offer.pharmacy),
            ].where((item) => item.id == id).firstOrNull;
            if (pharmacy != null) await _orderOnWhatsApp(pharmacy);
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                labelText: 'Buscar remédio',
                hintText: 'Ex: dipirona, paracetamol...',
                prefixIcon: Icon(Icons.medication_rounded),
              ),
              onChanged: _search,
            ),
            if (_medicines.isNotEmpty) ...[
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (final m in _medicines)
                      ListTile(
                        leading: const Icon(Icons.medication_outlined),
                        title: Text(m.name),
                        subtitle: Text(m.category),
                        onTap: () => _selectMedicine(m),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (!_loading && _selected != null) ...[
              Text(
                '${_selected!.name} — por distância',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              _pharmacyGrid([
                for (final offer in _offers)
                  _pharmacyCard(offer.pharmacy, trailing: offer.priceLabel),
              ]),
            ],
            if (!_loading && _selected == null) ...[
              const Text(
                'Farmácias próximas',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              _pharmacyGrid([for (final p in _nearby) _pharmacyCard(p)]),
            ],
          ],
        ),
      ),
    );
  }

  String? _whatsappPhone(Pharmacy pharmacy) {
    var number = (pharmacy.phone ?? '').replaceAll(RegExp(r'\D'), '');
    if (number.length == 10 || number.length == 11) number = '55$number';
    return RegExp(r'^55\d{10,11}$').hasMatch(number) ? number : null;
  }

  Future<void> _orderOnWhatsApp(Pharmacy pharmacy) async {
    final phone = _whatsappPhone(pharmacy);
    if (phone == null) return;
    final medicine = _selected;
    final message = medicine == null
        ? 'Olá! Gostaria de fazer um pedido na ${pharmacy.name}.'
        : 'Olá! Gostaria de consultar o preço e a disponibilidade de '
              '${medicine.name}${medicine.dosage == null ? '' : ' ${medicine.dosage}'}.';
    try {
      final opened = await launchUrl(
        Uri.https('wa.me', '/$phone', {'text': message}),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Mostra a mesma orientação se o aplicativo não puder ser aberto.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
    );
  }

  Widget _pharmacyLogo(Pharmacy pharmacy) {
    final url = pharmacy.logoUrl;
    if (url == null || url.isEmpty) return _fallbackIcon();
    final isSvg =
        Uri.tryParse(url)?.path.toLowerCase().endsWith('.svg') ?? false;
    return Container(
      width: 96,
      height: 52,
      padding: const EdgeInsets.all(6),
      color: Colors.white,
      child: isSvg
          ? SvgPicture.network(
              url,
              semanticsLabel: 'Logotipo de ${pharmacy.name}',
              placeholderBuilder: (_) => _fallbackIcon(),
              errorBuilder: (_, _, _) => _fallbackIcon(),
            )
          : Image.network(
              url,
              fit: BoxFit.contain,
              semanticLabel: 'Logotipo de ${pharmacy.name}',
              errorBuilder: (_, _, _) => _fallbackIcon(),
            ),
    );
  }

  /// Grade com 2 colunas: cada linha da tela contém 2 cards lado a lado.
  Widget _pharmacyGrid(List<Widget> cards) => LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final width = (constraints.maxWidth - gap) / 2;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final card in cards) SizedBox(width: width, child: card),
            ],
          );
        },
      );

  /// Card compacto (meia largura): foto/logo, nome, endereço,
  /// distância + preço e as ações (carro, moto, WhatsApp).
  Widget _pharmacyCard(Pharmacy p, {String? trailing}) => Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (p.imageUrl != null && p.imageUrl!.isNotEmpty)
              Image.network(
                p.imageUrl!,
                height: 92,
                width: double.infinity,
                fit: BoxFit.cover,
                semanticLabel: 'Foto de ${p.name}',
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              )
            else if (p.logoUrl != null && p.logoUrl!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                child: Center(child: _pharmacyLogo(p)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: BrandColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${p.address}${p.neighborhood != null ? ' — ${p.neighborhood}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: BrandColors.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (p.distanceLabel.isNotEmpty)
                        Text(
                          p.distanceLabel,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: BrandColors.muted,
                          ),
                        ),
                      if (trailing != null) ...[
                        const Spacer(),
                        Flexible(
                          child: Text(
                            trailing,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: BrandColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _cardAction(
                        icon: const Icon(
                          Icons.directions_car_rounded,
                          size: 15,
                        ),
                        label: 'Carro',
                        onTap: () =>
                            context.pop((pharmacy: p, category: 'carro')),
                      ),
                      _cardAction(
                        icon: const Icon(
                          Icons.two_wheeler_rounded,
                          size: 15,
                        ),
                        label: 'Moto',
                        onTap: () =>
                            context.pop((pharmacy: p, category: 'moto')),
                      ),
                      _cardAction(
                        icon: const FaIcon(
                          FontAwesomeIcons.whatsapp,
                          size: 14,
                        ),
                        label: _whatsappPhone(p) == null
                            ? 'Sem WhatsApp'
                            : 'WhatsApp',
                        onTap: () => _orderOnWhatsApp(p),
                        enabled: _whatsappPhone(p) != null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  /// Botão de ação reduzido para caber no card de meia largura.
  Widget _cardAction({
    required Widget icon,
    required String label,
    required VoidCallback onTap,
    bool enabled = true,
  }) =>
      OutlinedButton.icon(
        onPressed: enabled ? onTap : null,
        icon: icon,
        label: Text(label, style: const TextStyle(fontSize: 11.5)),
        style: OutlinedButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: BrandColors.ink,
        ),
      );

  Widget _fallbackIcon() => Container(
    width: 72,
    height: 72,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      Icons.local_pharmacy_rounded,
      size: 40,
      color: BrandColors.primary,
    ),
  );
}
