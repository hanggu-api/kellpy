import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../theme/brand_theme.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/app_ui/app_status_view.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/logout_confirmation_dialog.dart';
import '../../services/support_service.dart';
import '../../modules/media/profile_photo_editor.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';

class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key, this.layoutClient});

  final http.Client? layoutClient;

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  String _screenTitle = 'Perfil';
  bool _savingAvatar = false;

  Future<void> _changeAvatar() async {
    if (_savingAvatar) return;
    try {
      final auth = context.read<AuthProvider>();
      final avatarUrl = await selectProfileAvatar(
        context,
        hasCurrentPhoto: avatarImageProvider(auth.user?.avatarUrl) != null,
      );
      if (avatarUrl == null || !mounted) return;

      setState(() => _savingAvatar = true);
      await auth.saveUserAvatar(avatarUrl);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            avatarUrl.isEmpty
                ? 'Foto do perfil removida.'
                : 'Foto do perfil atualizada.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingAvatar = false);
    }
  }

  Future<void> _openSupport() async {
    final subject = TextEditingController();
    final message = TextEditingController();
    final send = await showAppFullscreenModal<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Falar com suporte'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: subject,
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
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (send != true || !mounted) return;
    try {
      await SupportService(
        () => context.read<AuthProvider>().token,
      ).createTicket(
        subject: subject.text.trim(),
        message: message.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitação enviada ao suporte.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _editPersonalData() async {
    final user = context.read<AuthProvider>().user;
    final name = TextEditingController(text: user?.name ?? '');
    final phone = TextEditingController(text: user?.phone ?? '');
    final email = TextEditingController(text: user?.email ?? '');
    final save = await showAppFullscreenModal<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dados pessoais'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefone'),
              ),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().updateProfile(
        name: name.text.trim(),
        phone: phone.text.trim(),
        email: email.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Perfil atualizado.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final save = await showAppFullscreenModal<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Alterar senha'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Senha atual'),
            ),
            TextField(
              controller: next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Nova senha (mínimo 8 caracteres)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Alterar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().changePassword(
        currentPassword: current.text,
        newPassword: next.text,
      );
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _logout() async {
    final confirmed = await showLogoutConfirmationDialog(context);
    if (confirmed != true || !mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/home');
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_profile',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 3),
        client: widget.layoutClient,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'client.profile.update': (values) async {
            await context.read<AuthProvider>().updateProfile(
              name: values['name']?.toString() ?? '',
              phone: values['phone']?.toString() ?? '',
              email: values['email']?.toString() ?? '',
            );
          },
          'client.password.change': (values) async {
            await context.read<AuthProvider>().changePassword(
              currentPassword: values['currentPassword']?.toString() ?? '',
              newPassword: values['newPassword']?.toString() ?? '',
            );
            if (context.mounted) context.go('/login');
          },
          'client.support.create': (values) async {
            await SupportService(
              () => context.read<AuthProvider>().token,
            ).createTicket(
              subject: values['subject']?.toString() ?? '',
              message: values['message']?.toString() ?? '',
            );
          },
          'auth.logout': (_) => _logout(),
          'navigation.client.history': (_) async {
            await context.push('/client/history');
          },
          'navigation.client.notifications': (_) async {
            await context.push('/client/notifications');
          },
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing12,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing32,
          ),
          children: [
            _ProfileHeader(
              name: user?.name ?? 'Cliente',
              email: user?.email,
              phone: user?.phone,
              avatar: avatarImageProvider(user?.avatarUrl),
              uploading: _savingAvatar,
              onChangePhoto: _changeAvatar,
            ),
            const SizedBox(height: AppAppearance.layoutSize18),
            _SectionCard(
              title: 'Sua conta',
              children: [
                _ProfileTile(
                  Icons.person_outline_rounded,
                  'Dados pessoais',
                  'Nome, telefone e e-mail',
                  onTap: _editPersonalData,
                ),
                _ProfileTile(
                  Icons.lock_outline_rounded,
                  'Segurança',
                  'Senha e acesso à conta',
                  onTap: _changePassword,
                ),
                _ProfileTile(
                  Icons.notifications_none_rounded,
                  'Notificações',
                  'Preferências de avisos',
                  onTap: () => context.push('/client/notifications'),
                ),
                _ProfileTile(
                  Icons.logout_rounded,
                  'Sair',
                  'Encerrar sessão atual',
                  onTap: _logout,
                ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize14),
            _SectionCard(
              title: 'Sua experiência',
              children: [
                _ProfileTile(
                  Icons.receipt_long_outlined,
                  'Histórico de viagens',
                  'Veja suas corridas anteriores',
                  onTap: () => context.push('/client/history'),
                ),
                _ProfileTile(
                  Icons.health_and_safety_outlined,
                  'Contatos de confiança',
                  'Configure quem recebe o SOS da corrida',
                  onTap: () => context.push('/client/trusted-contacts'),
                ),
                _ProfileTile(
                  Icons.table_restaurant_outlined,
                  'Acesso de garçom',
                  'Aceite convites e atenda mesas vinculadas',
                  onTap: () => context.push('/client/store-staff'),
                ),
                _ProfileTile(
                  Icons.help_outline_rounded,
                  'Ajuda e suporte',
                  'Fale com o Killpy',
                  onTap: _openSupport,
                ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize22),
            const Text(
              'Zona de segurança',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeBody,
                fontWeight: AppAppearance.fontWeightBlack,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize6),
            const Text(
              'Para excluir sua conta, será necessário confirmar sua senha.',
              style: TextStyle(color: BrandColors.muted),
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            const AccountDeletionButton(),
          ],
        ),
      ),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/profile',
      ),
    );
  }
}

class ClientHistoryScreen extends StatefulWidget {
  const ClientHistoryScreen({super.key});

  @override
  State<ClientHistoryScreen> createState() => _ClientHistoryScreenState();
}

class _ClientHistoryScreenState extends State<ClientHistoryScreen> {
  bool _loading = true;
  String? _error;
  String _screenTitle = 'Histórico de viagens';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await context.read<ServiceProvider>().loadServices();
      } catch (e) {
        _error = e.toString().replaceFirst('Exception: ', '');
      }
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final requests = context.watch<ServiceProvider>().requests;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/profile');
            }
          },
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_history',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 3),
        bindings: {
          'history.count': requests.length,
          'history.hasTrips': requests.isNotEmpty,
        },
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: _loading
            ? const Center(child: ClientListCardSkeletonList(itemCount: 3))
            : _error != null
            ? AppStatusView(icon: Icons.cloud_off_rounded, message: _error!)
            : requests.isEmpty
            ? const Center(child: Text('Você ainda não fez viagens.'))
            : ListView.separated(
                padding: const EdgeInsets.all(AppAppearance.spacing16),
                itemCount: requests.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppAppearance.layoutSize10),
                itemBuilder: (_, index) =>
                    _HistoryTile(request: requests[index]),
              ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final ServiceRequest request;
  const _HistoryTile({required this.request});

  @override
  Widget build(BuildContext context) {
    final paymentPending =
        request.status == 'COMPLETED' &&
        request.paymentStatus != 'PAID' &&
        const {
          'CARD',
          'PIX',
          'MERCADOPAGO_CARD',
          'MERCADOPAGO_POINT',
        }.contains(request.paymentMethod);
    final statusLabel = paymentPending
        ? 'COMPLETED • pagamento pendente'
        : request.status;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const SizedBox(
              width: 40,
              height: 40,
              child: Icon(Icons.route_rounded),
            ),
            title: Text(
              request.destAddress ?? 'Destino não informado',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '$statusLabel • ${request.createdAt.day.toString().padLeft(2, '0')}/${request.createdAt.month.toString().padLeft(2, '0')}/${request.createdAt.year}',
            ),
            trailing: request.suggestedPrice == null
                ? null
                : Text('R\$ ${request.suggestedPrice!.toStringAsFixed(2)}'),
          ),
          if (paymentPending)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing16,
                AppAppearance.spacing0,
                AppAppearance.spacing16,
                AppAppearance.spacing12,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => context.push(
                    request.paymentMethod == 'MERCADOPAGO_CARD'
                        ? '/client/card-payment/${request.id}'
                        : '/client/ride-details/${request.id}',
                  ),
                  icon: const Icon(Icons.credit_card_rounded),
                  label: Text(switch (request.paymentMethod) {
                    'MERCADOPAGO_CARD' => 'Retomar pagamento Mercado Pago',
                    'MERCADOPAGO_POINT' =>
                      'Ver status da cobrança na maquininha',
                    'PIX' => 'Ver pagamento Pix pendente',
                    _ => 'Retomar pagamento com cartão',
                  }),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  final String name;
  final String? email;
  final String? phone;
  final ImageProvider<Object>? avatar;
  final bool uploading;
  final VoidCallback onChangePhoto;

  const _ProfileHeader({
    required this.name,
    required this.avatar,
    required this.uploading,
    required this.onChangePhoto,
    this.email,
    this.phone,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppAppearance.spacing20),
    decoration: BoxDecoration(
      color: AppAppearance.surface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
      boxShadow: const [AppAppearance.componentShadow06],
    ),
    child: Row(
      children: [
        Tooltip(
          message: 'Alterar foto do perfil',
          child: Semantics(
            button: true,
            label: 'Alterar foto do perfil',
            child: Material(
              color: AppAppearance.surface,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: uploading ? null : onChangePhoto,
                child: SizedBox.square(
                  dimension: AppAppearance.layoutSize64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircleAvatar(
                        radius: AppAppearance.layoutSize32,
                        backgroundColor: AppAppearance.surface,
                        backgroundImage: avatar,
                        child: avatar == null
                            ? const Icon(
                                Icons.person_rounded,
                                size: AppAppearance.layoutSize34,
                                color: BrandColors.primary,
                              )
                            : null,
                      ),
                      if (uploading)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppAppearance.paletteBlack.withValues(
                                  alpha: 0.4,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: SizedBox(
                                  width: AppAppearance.layoutSize20,
                                  height: AppAppearance.layoutSize20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppAppearance.paletteWhite,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        const Positioned(
                          right: 0,
                          bottom: 0,
                          child: CircleAvatar(
                            radius: AppAppearance.layoutSize12,
                            backgroundColor: AppAppearance.paletteWhite,
                            child: Icon(
                              Icons.photo_camera_outlined,
                              size: AppAppearance.layoutSize14,
                              color: BrandColors.primary,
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
        const SizedBox(width: AppAppearance.layoutSize16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeHeading,
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
              ),
              if (email != null && email!.isNotEmpty)
                Text(email!, style: const TextStyle(color: BrandColors.muted)),
              if (phone != null && phone!.isNotEmpty)
                Text(phone!, style: const TextStyle(color: BrandColors.muted)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Material(
    color: AppAppearance.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing18,
            AppAppearance.spacing16,
            AppAppearance.spacing18,
            AppAppearance.spacing4,
          ),
          child: Text(
            title,
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBlack),
          ),
        ),
        ...children,
      ],
    ),
  );
}

class _ProfileTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _ProfileTile(this.icon, this.title, this.subtitle, {this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: BrandColors.primary),
    title: Text(
      title,
      style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
    ),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap:
        onTap ??
        () => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$title ainda não está disponível.')),
        ),
  );
}
